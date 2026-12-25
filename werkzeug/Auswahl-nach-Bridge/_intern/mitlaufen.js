// Kommentare mitlaufen: schreibt jede Sekunde den Dateinamen des Fotos, das gerade in Camera Raw
// offen ist, nach <Ordner>/.kundenauswahl-live.js. Die Kommentar-Übersicht im Browser liest das.
// Start (durch die App „Auswahl nach Bridge“): osascript -l JavaScript mitlaufen.js <Ordner/> <PID der App>
// - Fensterposition kommt vom Fenster-Server von macOS (fragt Bridge/Camera Raw nicht ab, bremst nichts aus)
// - aufgenommen wird nur der schmale Titelstreifen oben im Camera-Raw-Fenster, gelesen per macOS-Texterkennung
// - endet von selbst, wenn die App beendet wird
ObjC.import('Foundation');
ObjC.import('CoreGraphics');
ObjC.import('AppKit');
ObjC.import('Vision');
const app = Application.currentApplication();
app.includeStandardAdditions = true;

// {x,y,w,h,pid} des Camera-Raw-Fensters, "!sr" wenn macOS keine Fensternamen verrät (Erlaubnis fehlt), sonst null
function findWindow() {
	const list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1 | 16, 0))) || [];
	let best = null, unnamed = false, named = false;
	for (const w of list) {
		const owner = w.kCGWindowOwnerName || '', name = w.kCGWindowName, b = w.kCGWindowBounds || {};
		if (!/^Adobe (Bridge|Photoshop)/.test(owner) || ![0, 8].includes(w.kCGWindowLayer || 0)) continue; // 8 = modales Fenster: so liegt Camera Raw, wenn Bridge vorne ist
		if (b.Width < 500 || b.Height < 300) continue;
		if (name === undefined || name === null) { unnamed = true; continue; }
		named = true;
		if (!/^Camera Raw/.test(name)) continue;
		if (!best || b.Width * b.Height > best.w * best.h)
			best = { x: Math.round(b.X), y: Math.round(b.Y), w: Math.round(b.Width), h: Math.round(b.Height), pid: w.kCGWindowOwnerPID };
	}
	if (best) return best;
	return unnamed && !named ? '!sr' : null;
}

function ocr(path) {
	const req = $.VNRecognizeTextRequest.alloc.init;
	req.setRecognitionLevel(0); // genau
	req.setUsesLanguageCorrection(false);
	const handler = $.VNImageRequestHandler.alloc.initWithURLOptions($.NSURL.fileURLWithPath(path), $.NSDictionary.dictionary);
	handler.performRequestsError($([req]), null);
	const res = req.results;
	if (!res || res.isNil()) return '';
	const out = [];
	for (let i = 0; i < res.count; i++) {
		const c = res.objectAtIndex(i).topCandidates(1);
		if (c.count > 0) out.push(ObjC.unwrap(c.objectAtIndex(0).string));
	}
	return out.join(' ');
}

function write(file, t) {
	const js = 'window.__live&&window.__live(' + JSON.stringify({ t: t, ts: Date.now() }) + ');';
	$(js).writeToFileAtomicallyEncodingError(file, true, 4, null);
}

function alive(pid) {
	if (!pid) return true;
	try { app.doShellScript('kill -0 ' + pid); return true; } catch (e) { return false; }
}

function run(argv) {
	let dir = argv[0] || '';
	if (!dir.endsWith('/')) dir += '/';
	const parent = argv[1] || '';
	const file = dir + '.kundenauswahl-live.js';
	const shot = app.doShellScript('echo "${TMPDIR:-/tmp}"').replace(/\/?$/, '/') + 'fotogalerie-live.png'; // immer dieselbe Datei, wird überschrieben
	let win = null, winAt = 0, n = 0, broughtFront = false;
	while (true) {
		if (n++ % 5 === 0 && !alive(parent)) break;
		let t = '';
		try {
			const now = Date.now();
			if (!win || now - winAt > 5000) { win = findWindow(); winAt = now; }
			if (win === '!sr') { t = '!sr'; win = null; }
			else if (win) {
				// Camera Raw einmal nach vorne holen, damit der Browser nicht davor liegt
				if (!broughtFront) {
					broughtFront = true;
					const ra = $.NSRunningApplication.runningApplicationWithProcessIdentifier(win.pid);
					if (ra && !ra.isNil()) ra.activateWithOptions(2); // NSApplicationActivateIgnoringOtherApps
				}
				app.doShellScript('screencapture -x -R' + win.x + ',' + win.y + ',' + win.w + ',34 ' + shot);
				t = ocr(shot);
				if (t.indexOf('.') < 0) win = null; // kein Dateiname: Fenster beim nächsten Mal neu suchen
				if (t === '') t = '!sr'; // Fenster da, aber gar kein Text: Erlaubnis Bildschirmaufnahme fehlt
			}
		} catch (e) { t = ''; win = null; }
		write(file, t);
		delay(1);
	}
	try { app.doShellScript('rm -f ' + JSON.stringify(shot)); } catch (e) {}
}
