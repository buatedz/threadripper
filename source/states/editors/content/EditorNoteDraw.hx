package states.editors.content;

import objects.Note;
import flixel.FlxBasic;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.graphics.frames.FlxFrame;
import flixel.math.FlxMatrix;
import openfl.geom.ColorTransform;

// draws editor notes off a few shared sprites instead of one Note each
// lane by lane so flixel batches them, stacked notes only draw once
@:access(states.editors.ChartingState)
class EditorNoteDraw extends FlxBasic
{
	public var groups:Array<FlxTypedGroup<MetaNote>> = [];

	var heads:Map<String, Note> = [];
	var skin:String = null;
	var sus:FlxSprite;
	var lanes:Array<Array<MetaNote>> = [];
	var evs:Array<MetaNote> = [];

	// groups got rebuilt, redo the lane lists next draw
	public var dirty:Bool = true;
	// what actually got drawn last frame, for the info box
	public var drawn:Int = 0;
	var taps:Array<Array<Array<MetaNote>>> = [];
	var holds:Array<Array<Array<MetaNote>>> = [];
	var reach:Array<Float> = [];
	var lens:Array<Int> = [];
	var top:Float = 0;

	// whatever is still in the pack gets drawn straight off its arrays, no MetaNotes
	public var ed:ChartingState;
	var lastY:Array<Int> = [];
	var labelOf:Array<Int> = [];
	var headCache:Array<Note> = [];
	var labels:Array<FlxText> = [];
	var labelX:Array<Float> = [];
	var labelY:Array<Float> = [];
	var labelA:Array<Float> = [];
	// packed heads get sorted into lanes first so the same shader draws back to back
	var laneY:Array<Array<Float>> = [];
	var laneA:Array<Array<Float>> = [];
	var laneS:Array<Array<Note>> = [];

	var mtx:FlxMatrix = new FlxMatrix();
	var ct:ColorTransform = new ColorTransform();

	public function new()
	{
		super();
		active = false;
	}

	// how long the last draw took, for the info box
	public var ms:Float = 0;

	override function draw()
	{
		var t0:Float = haxe.Timer.stamp();
		drawAll();
		ms = (haxe.Timer.stamp() - t0) * 1000;
	}

	function drawAll()
	{
		var cam:FlxCamera = cameras[0];
		if(cam == null) return;

		var key:String = '${PlayState.SONG.arrowSkin}|${PlayState.SONG.disableNoteRGB}|${PlayState.isPixelStage}';
		if(key != skin)
		{
			clearHeads();
			skin = key;
		}

		var grid:Float = ChartingState.GRID_SIZE;
		top = cam.scroll.y - grid;
		var bot:Float = cam.scroll.y + cam.height + grid;
		if(dirty || stale()) rebuild();
		for(l in lanes) l.resize(0);

		// only whats on screen, skip the whole stack on one pixel
		for (gi in 0...taps.length)
		{
			var from:Float = top - reach[gi] - grid;
			for(lane => arr in taps[gi]) if(arr.length > 0) walk(arr, lane, from, bot, true);
			for (lane => arr in holds[gi]) if(arr.length > 0) walk(arr, lane, from, bot, false);
		}

		drawn = evs.length;
		for (arr in lanes) drawn += arr.length;
		drawn += drawPacked(bot);
		for (arr in lanes)
		{
			if(arr.length < 1) continue;
			// tails first so heads sit on top
			for (n in arr) if(n.hasSustain && !n.loaded) drawSus(n);
			for(n in arr)
			{
				if(n.loaded) n.draw();
				else drawHead(n);
			}
		}

		for (arr in lanes)
		{
			for(n in arr)
			{
				var txt:FlxText = n.typeText;
				if(txt == null || n.loaded || !txt.exists || !txt.visible) continue;
				quadText(txt, n.x + grid/2 - txt.width/2, n.y + grid/2 - txt.height/2, n.alpha);
			}
		}

		for (e in evs) if(e.exists && e.visible) e.draw();
	}

	function stale():Bool
	{
		if(lens.length != groups.length) return true;
		for(i in 0...groups.length) if(groups[i].length != lens[i]) return true;
		return false;
	}

	function rebuild()
	{
		dirty = false;
		taps = [];
		holds = [];
		reach = [];
		lens = [];
		evs = [];
		for (g in groups)
		{
			var t:Array<Array<MetaNote>> = [];
			var h:Array<Array<MetaNote>> = [];
			var r:Float = 0;
			for (i in 0...g.length)
			{
				var n:MetaNote = g.members[i];
				if(n == null) continue;
				if(n.isEvent)
				{
					evs.push(n);
					continue;
				}
				var lane:Int = Std.int(n.songData[1]);
				if(lane < 0) lane = 0;
				var into:Array<Array<MetaNote>> = n.hasSustain ? h : t;
				while(into.length <= lane) into.push([]);
				into[lane].push(n);
				if(n.hasSustain && n.susH > r) r = n.susH;
			}
			taps.push(t);
			holds.push(h);
			reach.push(r);
			lens.push(g.length);
		}
	}

	function walk(arr:Array<MetaNote>, lane:Int, from:Float, to:Float, dedupe:Bool)
	{
		while(lanes.length <= lane) lanes.push([]);
		var out:Array<MetaNote> = lanes[lane];
		var grid:Float = ChartingState.GRID_SIZE;
		var len:Int = arr.length;
		var i:Int = lowerBound(arr, from, 0, len);
		while(i < len)
		{
			var n:MetaNote = arr[i];
			if(n.y > to) break;
			i++;
			if(!n.exists || !n.visible) continue;
			var hold:Bool = n.hasSustain;
			if(n.y + grid + (hold ? n.susH : 0) < top) continue;
			out.push(n);
			if(!dedupe || hold) continue;

			// everything till the next pixel is hidden under this one anyway
			var want:Float = n.y + 1;
			if(i < len && arr[i].y < want)
			{
				var step:Int = 1;
				var hi:Int = i;
				while(hi < len && arr[hi].y < want)
				{
					i = hi;
					hi += step;
					step <<= 1;
				}
				i = lowerBound(arr, want, i, hi < len ? hi : len);
			}
		}
	}

	static function lowerBound(arr:Array<MetaNote>, y:Float, lo:Int, hi:Int):Int
	{
		while(lo < hi)
		{
			var mid:Int = (lo + hi) >> 1;
			if(arr[mid].y < y) lo = mid + 1;
			else hi = mid;
		}
		return lo;
	}

	function drawPacked(bot:Float):Int
	{
		if(ed == null || ed.pack == null || PlayState.SONG == null) return 0;
		var pack:NotePack = ed.pack;
		var times:Array<Float> = ed.cachedSectionTimes;
		if(times == null || times.length < 2) return 0;
		var cur:Int = ed.curSec;
		var grid:Float = ChartingState.GRID_SIZE;
		var zoom:Float = ed.curZoom;
		var cols:Int = ChartingState.GRID_COLUMNS_PER_PLAYER;
		var x0:Float = ed.gridBg.x + (ChartingState.SHOW_EVENT_COLUMN ? grid : 0);
		var songPos:Float = Conductor.songPosition;

		// same label numbers MetaNote would pick
		labelOf.resize(0);
		for (ty in pack.types) labelOf.push(ty == null || ed.noteTypes == null ? 0 : ed.noteTypes.indexOf(ty));
		headCache.resize(0);
		for (arr in laneY) arr.resize(0);
		for (arr in laneA) arr.resize(0);
		for (arr in laneS) arr.resize(0);
		labels.resize(0);
		labelX.resize(0);
		labelY.resize(0);
		labelA.resize(0);

		var count:Int = 0;
		for (s in cur - 1...cur + 2)
		{
			if(s < 0 || s >= times.length) continue;
			if(s < cur && !(ed.showPreviousSection && ed.prevGridBg.visible)) continue;
			if(s > cur && !(ed.showNextSection && ed.nextGridBg.visible)) continue;
			var ps:NotePack.PackSec = pack.sorted(s);
			if(ps == null) continue;
			var cr:Float = ed.cachedSectionCrochets[s];
			if(cr <= 0) continue;

			var st:Float = times[s];
			var k:Float = grid * 4 * zoom / cr;
			var base:Float = ed.cachedSectionRow[s] * grid * zoom;
			var step:Float = cr / 4;
			var behind:Bool = s != cur;
			var from:Float = st + (top - grid - base) / k;
			var to:Float = st + (bot - base) / k;
			var n:Int = ps.t.length;

			// UGHH I FUCKING HATE YOU DIE PIECE OF SHIT
			var i:Int = ps.lower(from - step * 128);
			var row:Int = -0x7FFFFFFF;
			var inRow:Int = 0;
			while(i < n)
			{
				var t:Float = ps.at(i);
				if(t > to) break;
				var iy:Int = Std.int(Math.max((t - st) * k + base, -150));
				if(iy != row)
				{
					row = iy;
					inRow = 0;
				}
				else if(++inRow > MAX_ROW)
				{
					i = nextRow(ps, i, row, st, base, k);
					continue;
				}
				var l:Float = ps.lAt(i);
				var lane:Int = ps.dAt(i) & 0xFF;
				i++;
				if(l <= 0) continue;
				var v:Float = Math.round(l / (step / 2)) * (step / 2);
				if(Math.min(v, step * 128) <= 0) continue;
				var h:Float = Math.max(grid / 4, (Math.round((v * grid + grid) / step) * zoom) - grid / 2);
				var y:Float = Math.max((t - st) * k + base, -150);
				if(y + grid + h < top) continue;
				drawSusAt(x0 + grid * lane, y, h, behind ? 0.4 : (t >= songPos ? 1 : 0.6));
			}

			// heads, one per pixel per lane
			for (q in 0...lastY.length) lastY[q] = -0x7FFFFFFF;
			i = ps.lower(from);
			row = -0x7FFFFFFF;
			inRow = 0;
			while(i < n)
			{
				var t:Float = ps.at(i);
				if(t > to) break;
				var y:Float = Math.max((t - st) * k + base, -150);
				var iy:Int = Std.int(y);
				if(iy != row)
				{
					row = iy;
					inRow = 0;
				}
				else if(++inRow > MAX_ROW)
				{
					i = nextRow(ps, i, row, st, base, k);
					continue;
				}
				var d:Int = ps.dAt(i);
				i++;
				var lane:Int = d & 0xFF;
				while(lastY.length <= lane) lastY.push(-0x7FFFFFFF);
				if(lastY[lane] == iy) continue;
				lastY[lane] = iy;

				var ty:Int = d >>> 8;
				var id:Int = ty * cols + lane % cols;
				var spr:Note = headCache[id];
				if(spr == null) headCache[id] = spr = headFor(lane % cols, pack.types[ty]);
				var a:Float = behind ? 0.4 : (t >= songPos ? 1 : 0.6);
				var x:Float = x0 + grid * lane;
				while(laneY.length <= lane)
				{
					laneY.push([]);
					laneA.push([]);
					laneS.push([]);
				}
				laneY[lane].push(y);
				laneA[lane].push(a);
				laneS[lane].push(spr);
				count++;

				var num:Int = labelOf[ty];
				if(num == 0) continue;
				var txt:FlxText = MetaNote.noteTypeTexts.get(num);
				if(txt == null || !txt.exists || !txt.visible) continue;
				labels.push(txt);
				labelX.push(x + grid/2 - txt.width/2);
				labelY.push(y + grid/2 - txt.height/2);
				labelA.push(a);
			}
		}

		for (lane in 0...laneY.length)
		{
			var ys:Array<Float> = laneY[lane];
			var x:Float = x0 + grid * lane;
			for (j in 0...ys.length) placeHead(laneS[lane][j], x, ys[j], laneA[lane][j], 1);
		}

		// labels last so the heads still batch
		for (j in 0...labels.length)
		{
			quadText(labels[j], labelX[j], labelY[j], labelA[j]);
		}
		return count;
	}

	// every lane in a row shows up way before this in practice, anything past it is hidden under the first ones
	inline static var MAX_ROW:Int = 48;

	// first note whose y lands on the next pixel row
	static function nextRow(ps:NotePack.PackSec, i:Int, row:Int, st:Float, base:Float, k:Float):Int
	{
		var j:Int = ps.lower(st + (row + 1 - base) / k);
		return j > i ? j : i + 1;
	}

	function headFor(data:Int, type:String):Note
	{
		var k:String = data + '|' + type;
		var s:Note = heads.get(k);
		if(s == null)
		{
			s = new Note(0, data, null, false, true);
			s.useExtraKeys(ChartingState.GRID_COLUMNS_PER_PLAYER);
			s.noteType = type;
			MetaNote.fit(s);
			s.scrollFactor.x = 0;
			s.active = false;
			heads.set(k, s);
		}
		return s;
	}

	// FlxSprite.drawComplex minus everything a chart note never uses, straight into the camera's quad batch
	function placeHead(s:Note, x:Float, y:Float, a:Float, t:Float)
	{
		var cam:FlxCamera = cameras[0];
		var f:FlxFrame = s.frame;
		if(f == null || cam == null) return;
		var grid:Float = ChartingState.GRID_SIZE;
		f.prepareMatrix(mtx);
		mtx.translate(-s.origin.x, -s.origin.y);
		mtx.scale(s.scale.x, s.scale.y);
		mtx.translate(x + (grid - s.width) / 2 - s.offset.x + s.origin.x, y + (grid - s.height) / 2 - s.offset.y + s.origin.y - cam.scroll.y);
		ct.redMultiplier = ct.greenMultiplier = ct.blueMultiplier = t;
		ct.alphaMultiplier = a;
		cam.drawPixels(f, null, mtx, ct, s.blend, s.antialiasing, s.shader);
	}

	function drawHead(n:MetaNote)
		placeHead(headFor(n.noteData, n.noteType), n.x, n.y, n.alpha, n.tintAt == MetaNote.frame ? n.tint : 1);

	inline function drawSus(n:MetaNote)
		drawSusAt(n.x, n.y, n.susH, n.alpha);

	function drawSusAt(x:Float, y:Float, h:Float, a:Float)
	{
		if(sus == null)
		{
			sus = new FlxSprite().makeGraphic(1, 1, FlxColor.WHITE);
			sus.scrollFactor.x = 0;
			sus.active = false;
		}
		var grid:Float = ChartingState.GRID_SIZE;
		var cam:FlxCamera = cameras[0];
		if(cam == null || sus.frame == null) return;
		// 1x1 white pixel stretched, no need to resize a sprite for every single tail
		sus.frame.prepareMatrix(mtx);
		mtx.scale(8, h);
		mtx.translate(x + grid/2 - 4, y + grid/2 - cam.scroll.y);
		ct.redMultiplier = ct.greenMultiplier = ct.blueMultiplier = 1;
		ct.alphaMultiplier = a;
		cam.drawPixels(sus.frame, null, mtx, ct, null, sus.antialiasing, null);
	}

	function quadText(txt:FlxText, x:Float, y:Float, a:Float)
	{
		var cam:FlxCamera = cameras[0];
		if(cam == null) return;
		@:privateAccess txt.regenGraphic(); // does nothing unless the text changed
		var f:FlxFrame = txt.frame;
		if(f == null) return;
		f.prepareMatrix(mtx);
		mtx.translate(-txt.origin.x, -txt.origin.y);
		mtx.scale(txt.scale.x, txt.scale.y);
		mtx.translate(x - txt.offset.x + txt.origin.x, y - txt.offset.y + txt.origin.y - cam.scroll.y);
		ct.redMultiplier = ct.greenMultiplier = ct.blueMultiplier = 1;
		ct.alphaMultiplier = a;
		cam.drawPixels(f, null, mtx, ct, txt.blend, txt.antialiasing, txt.shader);
	}

	public function clearHeads()
	{
		for (s in heads) s.destroy();
		heads.clear();
	}

	override function destroy()
	{
		clearHeads();
		headCache = null;
		ed = null;
		sus = flixel.util.FlxDestroyUtil.destroy(sus);
		groups = null;
		taps = holds = null;
		evs = null;
		super.destroy();
	}
}
