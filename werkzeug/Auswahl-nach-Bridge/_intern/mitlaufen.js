// Kommentare mitlaufen: schreibt jede Sekunde den Dateinamen des Fotos, das gerade in Camera Raw
// offen ist, nach <Ordner>/.kundenauswahl-live.js. Die Kommentar-Übersicht im Browser liest das.
// Start (durch die App „Auswahl nach Bridge“): osascript -l JavaScript mitlaufen.js <Ordner/> <PID der App>
// - Fensterposition kommt vom Fenster-Server von macOS (fragt Bridge/Camera Raw nicht ab, bremst nichts aus)
// - aufgenommen wird nur der schmale Titelstreifen oben im Camera-Raw-Fenster, gelesen per macOS-Texterkennung
// - zeigt die Übersicht in einem eigenen Fenster auf dem Bildschirm, auf dem Camera Raw NICHT liegt
//   (ohne Browser, holt sich nie den Fokus – Camera Raw bleibt vorne)
// - endet von selbst, wenn die App beendet oder das Fenster geschlossen wird
ObjC.import('Foundation');
ObjC.import('Cocoa');
ObjC.import('WebKit');
ObjC.import('CoreGraphics');
ObjC.import('AppKit');
ObjC.import('Vision');
const app = Application.currentApplication();
app.includeStandardAdditions = true;

// {x,y,w,h,pid} des Camera-Raw-Fensters, "!sr" wenn macOS keine Fensternamen verrät (Erlaubnis fehlt), sonst null
function findWindow() {
	const list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1 | 16, 0))) || [];
	let best = null, unnamed = false, named = false, biggest = null;
	for (const w of list) {
		const owner = w.kCGWindowOwnerName || '', name = w.kCGWindowName, b = w.kCGWindowBounds || {};
		if (!/^Adobe (Bridge|Photoshop)/.test(owner) || ![0, 8].includes(w.kCGWindowLayer || 0)) continue; // 8 = modales Fenster: so liegt Camera Raw, wenn Bridge vorne ist
		if (b.Width < 500 || b.Height < 300) continue;
		const r = { x: Math.round(b.X), y: Math.round(b.Y), w: Math.round(b.Width), h: Math.round(b.Height), pid: w.kCGWindowOwnerPID };
		if (!biggest || r.w * r.h > biggest.w * biggest.h) biggest = r; // größtes Adobe-Fenster (auch ohne Namen bekannt)
		if (name === undefined || name === null) { unnamed = true; continue; }
		named = true;
		if (!/^Camera Raw/.test(name)) continue;
		if (!best || b.Width * b.Height > best.w * best.h)
			best = { x: Math.round(b.X), y: Math.round(b.Y), w: Math.round(b.Width), h: Math.round(b.Height), pid: w.kCGWindowOwnerPID };
	}
	lastAdobe = best || biggest;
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

let lastAdobe = null; // Camera Raw oder sonst das größte Bridge/Photoshop-Fenster: dort arbeitest du
// ---- Übersichtsfenster ----
let view = null, webv = null, placedOnce = false;
function screens() {
	const arr = $.NSScreen.screens, out = [];
	for (let i = 0; i < arr.count; i++) out.push(arr.objectAtIndex(i));
	return out;
}
function contains(scr, x, y) { const f = scr.frame; return x >= f.origin.x && x < f.origin.x + f.size.width && y >= f.origin.y && y < f.origin.y + f.size.height; }
// Camera-Raw-Fenster (Koordinaten des Fenster-Servers, oben links) -> Bildschirm, auf dem es liegt
function screenOfCG(w) {
	const all = screens(); if (!all.length) return null;
	const H = all[0].frame.size.height, cx = w.x + w.w / 2, cy = H - (w.y + w.h / 2);
	return all.find(s => contains(s, cx, cy)) || null;
}
function sameScreen(a, b) { return a && b && a.frame.origin.x === b.frame.origin.x && a.frame.origin.y === b.frame.origin.y; }
function placeAwayFrom(busy) {
	const other = screens().find(s => !sameScreen(s, busy));
	if (!other) return false; // nur ein Bildschirm: Fenster bleibt, wo es ist
	view.setFrameDisplay(other.visibleFrame, true);
	view.orderFrontRegardless; // nach vorne auf DIESEM Bildschirm, ohne Camera Raw den Fokus zu nehmen
	return true;
}
function openView(html, dir) {
	const nsapp = $.NSApplication.sharedApplication;
	nsapp.setActivationPolicy(1); // kein Dock-Symbol, nimmt keinen Fokus
	view = $.NSWindow.alloc.initWithContentRectStyleMaskBackingDefer($.NSMakeRect(100, 100, 1200, 800), 1 | 2 | 4 | 8, 2, false);
	view.setReleasedWhenClosed(false);
	view.setTitle($('Kundenauswahl – Kommentare laufen mit'));
	view.setBackgroundColor($.NSColor.colorWithCalibratedWhiteAlpha(0.067, 1));
	webv = $.WKWebView.alloc.initWithFrameConfiguration($.NSMakeRect(0, 0, 1200, 800), $.WKWebViewConfiguration.alloc.init);
	view.setContentView(webv);
	webv.loadFileURLAllowingReadAccessToURL($.NSURL.fileURLWithPath(html), $.NSURL.fileURLWithPath(dir));
	// weg vom Camera-Raw-Bildschirm; ist Camera Raw noch nicht offen: weg vom Bildschirm mit der Maus
	const acr = findWindow(), m = $.NSEvent.mouseLocation;
	const busy = (lastAdobe && screenOfCG(lastAdobe)) || screens().find(s => contains(s, m.x, m.y));
	if (!placeAwayFrom(busy)) view.orderFrontRegardless;
}

function newestHtml(dir) {
	try { return app.doShellScript('cd ' + JSON.stringify(dir) + ' && ls -t Kundenauswahl*.html | head -n 1'); } catch (e) { return ''; }
}

function run(argv) {
	let dir = argv[0] || '';
	if (!dir.endsWith('/')) dir += '/';
	const parent = argv[1] || '';
	const file = dir + '.kundenauswahl-live.js';
	const shot = app.doShellScript('echo "${TMPDIR:-/tmp}"').replace(/\/?$/, '/') + 'fotogalerie-live.png'; // immer dieselbe Datei
	const html = newestHtml(dir);
	if (html && !argv.includes('--ohne-fenster')) openView(dir + html, dir);
	let win = null, winAt = 0, n = 0;

	function tick() {
		if (n++ % 5 === 0 && !alive(parent)) return stop();
		if (view && !view.isVisible) return stop(); // Fenster zugemacht = Mitlaufen beenden
		let t = '';
		try {
			const now = Date.now();
			if (!win || now - winAt > 5000) {
				win = findWindow(); winAt = now;
				// Übersicht auf den anderen Bildschirm, falls sie dort liegt, wo Camera Raw ist
				if (view && lastAdobe) {
					const acr = screenOfCG(lastAdobe);
					if (acr && (!placedOnce || sameScreen(view.screen, acr))) { placeAwayFrom(acr); placedOnce = true; }
				}
			}
			if (win === '!sr') { t = '!sr'; win = null; }
			else if (win) {
				app.doShellScript('screencapture -x -R' + win.x + ',' + win.y + ',' + win.w + ',34 ' + shot);
				t = ocr(shot);
				if (t.indexOf('.') < 0) win = null; // kein Dateiname: Fenster beim nächsten Mal neu suchen
				if (t === '') t = '!sr'; // Fenster da, aber gar kein Text: Erlaubnis Bildschirmaufnahme fehlt
			}
		} catch (e) { t = ''; win = null; }
		write(file, t);
	}
	function stop() {
		try { app.doShellScript('rm -f ' + JSON.stringify(shot)); } catch (e) {}
		$.NSApplication.sharedApplication.terminate(null);
		throw new Error('stop');
	}

	if (!view) { // ohne Fenster (keine Übersicht gefunden oder Test): einfache Schleife
		while (true) { try { tick(); } catch (e) { if (String(e).includes('stop')) return; } delay(1); }
	}
	ObjC.registerSubclass({ name: 'FKTicker', methods: { 'tick:': { types: ['void', ['id']], implementation: function (timer) { try { tick(); } catch (e) {} } } } });
	const ticker = $.FKTicker.alloc.init;
	$.NSTimer.scheduledTimerWithTimeIntervalTargetSelectorUserInfoRepeats(1.0, ticker, 'tick:', null, true);
	$.NSApplication.sharedApplication.run;
}
