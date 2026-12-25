// Draws the addon's soft-look media into Media/: white shapes with alpha, which the addon tints with SetVertexColor.
//   Media/Soft/disk16|32|64.tga  a disk filling the square; a quarter of it is a rounded corner (Style.Round)
//   Media/Soft/shadow.tga        a rounded window's drop shadow, radius Style.SHADOW.r and spread Style.SHADOW.s
//   Media/Icons/<name>.tga       line icons on a 24-unit grid (stroke 2, round caps and joins), 32x32
// Every shape is a distance function; each texel's alpha is the share of 8x8 samples inside it. TGA: uncompressed
// 32-bit BGRA, top-left origin, like Media/Guild.tga. Run: node tools/make_media.js (no packages needed).
'use strict';
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', 'Media');
const SS = 8; // samples per texel side

function writeTGA(file, size, alphaAt) {
	const buf = Buffer.alloc(18 + size * size * 4);
	buf[2] = 2; // uncompressed true colour
	buf.writeUInt16LE(size, 12);
	buf.writeUInt16LE(size, 14);
	buf[16] = 32;
	buf[17] = 0x28; // 8 alpha bits, top-left origin
	for (let y = 0; y < size; y++) {
		for (let x = 0; x < size; x++) {
			const a = Math.max(0, Math.min(255, Math.round(alphaAt(x, y) * 255)));
			const o = 18 + (y * size + x) * 4;
			buf[o] = 255; buf[o + 1] = 255; buf[o + 2] = 255; buf[o + 3] = a;
		}
	}
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, buf);
}

// coverage samples inside(px, py) (texel units) over each texel.
function coverage(inside) {
	return (x, y) => {
		let n = 0;
		for (let j = 0; j < SS; j++) {
			for (let i = 0; i < SS; i++) {
				if (inside(x + (i + 0.5) / SS, y + (j + 0.5) / SS)) n++;
			}
		}
		return n / (SS * SS);
	};
}

// --- Distance functions, in the 24-unit icon grid -------------------------------------------------------------------

function segDist(px, py, ax, ay, bx, by) {
	const dx = bx - ax, dy = by - ay;
	const len = dx * dx + dy * dy;
	const t = len === 0 ? 0 : Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / len));
	return Math.hypot(px - ax - t * dx, py - ay - t * dy);
}

function polyDist(px, py, pts, closed) {
	let d = Infinity;
	const n = pts.length;
	for (let i = 0; i < (closed ? n : n - 1); i++) {
		const a = pts[i], b = pts[(i + 1) % n];
		d = Math.min(d, segDist(px, py, a[0], a[1], b[0], b[1]));
	}
	return d;
}

function inPolygon(px, py, pts) {
	let c = false;
	for (let i = 0, j = pts.length - 1; i < pts.length; j = i++) {
		const [xi, yi] = pts[i], [xj, yj] = pts[j];
		if ((yi > py) !== (yj > py) && px < ((xj - xi) * (py - yi)) / (yj - yi) + xi) c = !c;
	}
	return c;
}

// Angles in degrees, 0 along +x and growing clockwise (y points down), a0 < a1.
function arcDist(px, py, cx, cy, r, a0, a1) {
	let a = (Math.atan2(py - cy, px - cx) * 180) / Math.PI;
	while (a < a0) a += 360;
	while (a >= a0 + 360) a -= 360;
	if (a <= a1) return Math.abs(Math.hypot(px - cx, py - cy) - r);
	const e0 = [cx + r * Math.cos((a0 * Math.PI) / 180), cy + r * Math.sin((a0 * Math.PI) / 180)];
	const e1 = [cx + r * Math.cos((a1 * Math.PI) / 180), cy + r * Math.sin((a1 * Math.PI) / 180)];
	return Math.min(Math.hypot(px - e0[0], py - e0[1]), Math.hypot(px - e1[0], py - e1[1]));
}

function rrectSD(px, py, x, y, w, h, r) {
	const cx = x + w / 2, cy = y + h / 2;
	const qx = Math.abs(px - cx) - (w / 2 - r), qy = Math.abs(py - cy) - (h / 2 - r);
	return Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - r;
}

// quad samples a quadratic Bezier curve into points (without its start).
function quad(p0, c, p1, n = 12) {
	const out = [];
	for (let i = 1; i <= n; i++) {
		const t = i / n, u = 1 - t;
		out.push([u * u * p0[0] + 2 * u * t * c[0] + t * t * p1[0], u * u * p0[1] + 2 * u * t * c[1] + t * t * p1[1]]);
	}
	return out;
}

// --- Icon shapes: each is a list of parts; a part is { d(px,py) } stroked at half width W/2, or { fill(px,py) } -----

const W = 2; // stroke width in grid units
const seg = (ax, ay, bx, by) => ({ d: (x, y) => segDist(x, y, ax, ay, bx, by) });
const line = (pts, closed = false) => ({ d: (x, y) => polyDist(x, y, pts, closed) });
const circle = (cx, cy, r) => ({ d: (x, y) => Math.abs(Math.hypot(x - cx, y - cy) - r) });
const arc = (cx, cy, r, a0, a1) => ({ d: (x, y) => arcDist(x, y, cx, cy, r, a0, a1) });
const rrect = (x0, y0, w, h, r) => ({ d: (x, y) => Math.abs(rrectSD(x, y, x0, y0, w, h, r)) });
const dot = (cx, cy, r) => ({ fill: (x, y) => Math.hypot(x - cx, y - cy) <= r });
const fillPoly = (pts) => ({ fill: (x, y) => inPolygon(x, y, pts) });
const fillRRect = (x0, y0, w, h, r) => ({ fill: (x, y) => rrectSD(x, y, x0, y0, w, h, r) <= 0 });
const thick = (part, width) => ({ d: part.d, w: width });

// person: a head and shoulders, the shoulders' right end at x = right.
function person(hx, hy, right) {
	const left = right - 14;
	return [
		circle(hx, hy, 4),
		line([[right, 21], [right, 19]]),
		arc(right - 4, 19, 4, 270, 360),
		seg(right - 4, 15, left + 4, 15),
		arc(left + 4, 19, 4, 180, 270),
		line([[left, 19], [left, 21]]),
	];
}

function shieldOutline() {
	const pts = [[4, 13], [4, 5.8]];
	pts.push(...quad([4, 5.8], [9, 5.6], [12, 2.6]));
	pts.push(...quad([12, 2.6], [15, 5.6], [20, 5.8]));
	pts.push([20, 13]);
	pts.push(...quad([20, 13], [20, 19.2], [12, 21.8]));
	pts.push(...quad([12, 21.8], [4, 19.2], [4, 13]));
	return pts;
}

function gear() {
	const pts = [];
	const ro = 10.2, ri = 7.6;
	for (let i = 0; i < 8; i++) {
		const a = i * 45 - 90;
		for (const [r, da] of [[ri, -17], [ro, -9], [ro, 9], [ri, 17]]) {
			const t = ((a + da) * Math.PI) / 180;
			pts.push([12 + r * Math.cos(t), 12 + r * Math.sin(t)]);
		}
	}
	return [line(pts, true), circle(12, 12, 3)];
}

function star(cx, cy, ro, ri) {
	const pts = [];
	for (let i = 0; i < 10; i++) {
		const r = i % 2 === 0 ? ro : ri;
		const t = ((i * 36 - 90) * Math.PI) / 180;
		pts.push([cx + r * Math.cos(t), cy + r * Math.sin(t)]);
	}
	return pts;
}

const ICONS = {
	close: [seg(6.5, 6.5, 17.5, 17.5), seg(17.5, 6.5, 6.5, 17.5)],
	check: [line([[5, 12.5], [10, 17.5], [19, 7]])],
	chevron: [line([[9, 5.5], [15.5, 12], [9, 18.5]])],
	arrow: [seg(4.5, 12, 19, 12), line([[13, 6], [19, 12], [13, 18]])],
	loot: [ // a gem
		line([[6, 3.5], [18, 3.5], [21.5, 9], [12, 21], [2.5, 9]], true),
		seg(2.5, 9, 21.5, 9),
		line([[10.5, 3.5], [8.5, 9], [12, 21]]),
		line([[13.5, 3.5], [15.5, 9], [12, 21]]),
	],
	raid: [ // two people
		...person(9, 7.5, 16),
		line([[22, 21], [22, 19]]),
		arc(18, 19, 4, 285, 360),
		arc(15, 7.5, 4, -70, 70),
	],
	guild: [line(shieldOutline(), true), line([[8.5, 11.5], [11, 14], [15.5, 9.5]])],
	options: gear(),
	sync: [
		arc(12, 12, 8.5, 180, 318),
		line([[20.5, 3.5], [20.5, 8.5], [15.5, 8.5]]),
		arc(12, 12, 8.5, 0, 138),
		line([[3.5, 20.5], [3.5, 15.5], [8.5, 15.5]]),
	],
	calendar: [rrect(3, 4.5, 18, 17, 2.5), seg(3, 10, 21, 10), seg(8, 2.5, 8, 6.5), seg(16, 2.5, 16, 6.5)],
	bank: [
		seg(3, 21.5, 21, 21.5),
		seg(6, 18, 6, 11), seg(10, 18, 10, 11), seg(14, 18, 14, 11), seg(18, 18, 18, 11),
		line([[12, 2.5], [20.5, 7.5], [3.5, 7.5]], true),
	],
	roster: [...person(9, 7.5, 16), seg(19.5, 8, 19.5, 14), seg(16.5, 11, 22.5, 11)],
	events: [line(star(12, 12.5, 10, 4.4), true)],
	roll: [ // a die
		rrect(3.5, 3.5, 17, 17, 3.5),
		dot(8.5, 8.5, 1.6), dot(15.5, 8.5, 1.6), dot(12, 12, 1.6), dot(8.5, 15.5, 1.6), dot(15.5, 15.5, 1.6),
	],
	awards: [ // a gift
		rrect(3, 8, 18, 4.5, 1),
		line([[19, 12.5], [19, 19], [17, 21], [7, 21], [5, 19], [5, 12.5]]),
		seg(12, 8, 12, 21),
		arc(7.5, 5.5, 2.5, 90, 270),
		line([[7.5, 3], ...quad([7.5, 3], [11, 3.4], [12, 8])]),
		arc(16.5, 5.5, 2.5, -90, 90),
		line([[16.5, 3], ...quad([16.5, 3], [13, 3.4], [12, 8])]),
	],
	activity: [line([[22, 12], [18, 12], [15, 21], [9, 3], [6, 12], [2, 12]])],
	minimap: [ // a map pin
		arc(12, 10, 8, 180, 360),
		line([[20, 10], ...quad([20, 10], [20, 16.5], [12, 21.8])]),
		line([[4, 10], ...quad([4, 10], [4, 16.5], [12, 21.8])]),
		circle(12, 10, 3),
	],
	bolt: [line([[13, 2], [3.5, 14], [12, 14], [11, 22], [20.5, 10], [12, 10]], true)],
	info: [circle(12, 12, 9.5), seg(12, 11, 12, 16.5), dot(12, 7.6, 1.35)],
	clock: [circle(12, 12, 9.5), line([[12, 7], [12, 12], [15.5, 14]])],
	done: [circle(12, 12, 9.5), line([[8, 12.3], [11, 15.3], [16.5, 9.3]])],
	undo: [
		line([[9, 14], [4, 9], [9, 4]]),
		seg(4, 9, 14.5, 9),
		arc(14.5, 14.5, 5.5, -90, 90),
		seg(14.5, 20, 11, 20),
	],
	record: [dot(12, 12, 6.5)],
	stop: [fillRRect(6, 6, 12, 12, 2.5)],
	tank: [line(shieldOutline(), true)],
	healer: [thick(seg(12, 5, 12, 19), 3.4), thick(seg(5, 12, 19, 12), 3.4)],
	dps: [ // a sword
		line([[14.5, 17.5], [3, 6], [3, 3], [6, 3], [17.5, 14.5]]),
		seg(13, 19, 19, 13), seg(16, 16, 20, 20), seg(19, 21, 21, 19),
	],
	invite: [...person(9, 7.5, 16), seg(19.5, 8, 19.5, 14), seg(16.5, 11, 22.5, 11)],
	left: [line([[15, 5.5], [8.5, 12], [15, 18.5]])],
	down: [line([[5.5, 9], [12, 15.5], [18.5, 9]])],
	plus: [seg(12, 5, 12, 19), seg(5, 12, 19, 12)],
	minus: [seg(5, 12, 19, 12)],
	lock: [rrect(4.5, 10.5, 15, 10.5, 2.5), line([[8, 10.5], [8, 7.5]]), arc(12, 7.5, 4, 180, 360), line([[16, 7.5], [16, 10.5]])],
	pencil: [line([[16.5, 3.5], [20.5, 7.5], [8.5, 19.5], [3.5, 20.5], [4.5, 15.5]], true), seg(14, 6, 18, 10)],
	flag: [seg(5, 21.5, 5, 3), line([[5, 4], [19, 4], [15.5, 9], [19, 14], [5, 14]])],
	horn: [ // a loudspeaker
		line([[3.5, 9.5], [8, 9.5], [18.5, 4.5], [18.5, 18], [8, 14.5], [3.5, 14.5]], true),
		line([[8, 14.5], [9.5, 20], [12.5, 20], [11.4, 15.8]]),
	],
	bag: [ // a pouch
		line([[8.5, 7.5], ...quad([8.5, 7.5], [3.5, 12.5], [4, 17]), ...quad([4, 17], [4.3, 21], [12, 21]),
			...quad([12, 21], [19.7, 21], [20, 17]), ...quad([20, 17], [20.5, 12.5], [15.5, 7.5])], true),
		line([[8.5, 7.5], [6.5, 3.5], [17.5, 3.5], [15.5, 7.5]]),
	],
	craft: [ // a hammer: its head across the handle
		line([[12.5, 3], [21, 11.5], [17.5, 15], [9, 6.5]], true),
		seg(13.2, 10.8, 4.5, 19.5),
	],
};

function drawIcon(name, parts, size = 32) {
	const k = 24 / size;
	const inside = (px, py) => {
		const x = px * k, y = py * k;
		for (const p of parts) {
			if (p.fill) { if (p.fill(x, y)) return true; } else if (p.d(x, y) <= (p.w || W) / 2) return true;
		}
		return false;
	};
	writeTGA(path.join(ROOT, 'Icons', name + '.tga'), size, coverage(inside));
}

// --- Soft shapes -------------------------------------------------------------------------------------------------------

function drawDisk(size) {
	const c = size / 2;
	writeTGA(path.join(ROOT, 'Soft', 'disk' + size + '.tga'), size, coverage((x, y) => Math.hypot(x - c, y - c) <= c));
}

// The shadow: texel (32, 32) is the corner arc's centre and the edge of the texture lies R + S from it; full inside
// the body's radius R, then a soft fall to nothing over the spread S.
const SHADOW_R = 10, SHADOW_S = 16;
function drawShadow(size = 64) {
	const c = size / 2;
	const t0 = SHADOW_R / (SHADOW_R + SHADOW_S);
	writeTGA(path.join(ROOT, 'Soft', 'shadow.tga'), size, (x, y) => {
		const t = Math.hypot(x + 0.5 - c, y + 0.5 - c) / c;
		if (t <= t0) return 1;
		const u = Math.min(1, (t - t0) / (1 - t0));
		return Math.exp(-3.4 * u * u) * (1 - u);
	});
}

// A rounded corner's outline, at two texels a unit: the arc's centre lies 2r from the texture's top left, its outer edge
// touches the texture's edges, and the line is one unit thick (ring) or two (bold). Style.Ring turns it for each corner.
function drawRing(name, r, thick) {
	const R = 2 * r, w = 2 * thick;
	writeTGA(path.join(ROOT, 'Soft', name + r + '.tga'), 32, coverage((x, y) => {
		const d = Math.hypot(x - R, y - R);
		return x <= R && y <= R && d <= R && d >= R - w;
	}));
}

// The mask that rounds a picture's corners.
function drawMask(size = 64) {
	writeTGA(path.join(ROOT, 'Soft', 'mask.tga'), size, coverage((x, y) => rrectSD(x, y, 1, 1, size - 2, size - 2, 11) <= 0));
}

for (const size of [16, 32, 64]) drawDisk(size);
for (const r of [6, 8, 10, 12, 14]) drawRing('ring', r, 1);
for (const r of [10, 12, 14]) drawRing('bold', r, 2);
drawMask();
drawShadow();
writeTGA(path.join(ROOT, 'Icons', 'dot.tga'), 16, coverage((x, y) => Math.hypot(x - 8, y - 8) <= 7));
for (const [name, parts] of Object.entries(ICONS)) drawIcon(name, parts);
console.log('media written:', 3 + 8 + 1 + 2 + Object.keys(ICONS).length, 'files');
