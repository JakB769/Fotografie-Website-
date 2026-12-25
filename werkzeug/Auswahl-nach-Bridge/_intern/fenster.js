// Liefert "x,y,breite,höhe" des Camera-Raw-Fensters (Bridge oder Photoshop), "!sr" wenn macOS
// die Fensternamen nicht verrät (Erlaubnis Bildschirmaufnahme fehlt), sonst "".
// Fragt nur den Fenster-Server von macOS, NICHT Bridge/Camera Raw selbst (bremst dort nichts aus).
ObjC.import('CoreGraphics');
ObjC.import('Foundation');
function run() {
	const ref = $.CGWindowListCopyWindowInfo(1 | 16, 0); // nur sichtbare Fenster, ohne Schreibtisch
	const list = ObjC.deepUnwrap(ObjC.castRefToObject(ref)) || [];
	let best = null, unnamed = false, named = false;
	for (const w of list) {
		const owner = w.kCGWindowOwnerName || '', name = w.kCGWindowName, b = w.kCGWindowBounds || {};
		if (!/^Adobe (Bridge|Photoshop)/.test(owner) || (w.kCGWindowLayer || 0) !== 0) continue;
		if (b.Width < 500 || b.Height < 300) continue;
		if (name === undefined || name === null) { unnamed = true; continue; }
		named = true;
		if (!/^Camera Raw/.test(name)) continue;
		if (!best || b.Width * b.Height > best.Width * best.Height) best = b;
	}
	if (best) return [best.X, best.Y, best.Width, best.Height].map(Math.round).join(',');
	return unnamed && !named ? '!sr' : '';
}
