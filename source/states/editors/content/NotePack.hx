package states.editors.content;

import backend.Song;
import notefield.chart.NoteSink;
import notefield.chart.NoteBuilder;

// every note in the chart as flat arrays, one bunch per section
// the editor only makes MetaNotes for whats near the screen, 39m MetaNotes ate 24gb of ram lmao
class NotePack implements NoteSink
{
	inline public static var SLOT_MS = 50;

	public var secs:Array<PackSec> = [];
	public var types:Array<String> = [null];
	var typeIds:Map<String, Int> = new Map();

	public var count:Float = 0;
	public var lanes:Array<Float> = [];
	public var cols:Int;

	// nps graph food, notes per 50ms
	public var slotP:Array<Int> = [];
	public var slotO:Array<Int> = [];
	public var stamp:Int = 0;

	// stuff that doesnt fit (events in sectionNotes, extra fields), these become real notes
	public var odds:Array<OddNote> = [];
	var swapped:Bool = false;

	public function new(cols:Int = 4)
	{
		this.cols = cols;
	}

	public static function fromSong(song:Dynamic, cols:Int):NotePack
	{
		var p:NotePack = new NotePack(cols);
		p.absorb(song);
		return p;
	}

	public function absorb(song:Dynamic)
	{
		if(song == null || song.notes == null) return;
		var list:Array<Dynamic> = song.notes;
		for (k => sec in list)
		{
			if(sec == null || sec.sectionNotes == null) continue;
			var notes:Array<Dynamic> = sec.sectionNotes;
			sec.sectionNotes = [];
			for(n in notes) if(n != null && Std.isOfType(n, Array)) odd(k, n);
		}
		finish();
	}

	public function adopt(root:Dynamic, name:String):SwagSong
	{
		var song:Dynamic = root;
		if(root != null && Reflect.hasField(root, 'song'))
		{
			var sub:Dynamic = Reflect.field(root, 'song');
			if(sub != null && Type.typeof(sub) == TObject) song = sub;
		}
		var fmt:String = song != null && song.format != null ? Std.string(song.format) : '';
		var legacy:Bool = !fmt.startsWith('psych_v1');

		var list:Array<Dynamic> = song != null && Std.isOfType(song.notes, Array) ? song.notes : [];
		// odd ones go back in so the converter sees them
		for (o in odds)
		{
			if(o.sec < 0 || o.sec >= list.length) continue;
			if(list[o.sec].sectionNotes == null) list[o.sec].sectionNotes = [];
			list[o.sec].sectionNotes.push(o.data);
		}
		odds = [];

		var swag:SwagSong = Song.fromObject(root, name);
		if(legacy && !swapped) convertLegacy(swag.notes);
		swapped = false;
		if(swag.notes != null)
		{
			for(k => sec in swag.notes)
			{
				var left:Array<Dynamic> = sec.sectionNotes;
				sec.sectionNotes = [];
				if(left != null) for (n in left) if(n != null) odd(k, n);
			}
		}
		finish();
		return swag;
	}

	function convertLegacy(sections:Array<SwagSection>)
	{
		if(sections == null) return;
		for (k in 0...secs.length)
		{
			if(secs[k] == null || secs[k].t.length == 0 || k >= sections.length) continue;
			var ps:PackSec = own(k);
			var must:Bool = sections[k].mustHitSection == true;
			for(i in 0...ps.d.length)
			{
				var d:Int = ps.d[i];
				var lane:Int = d & 0xFF;
				var to:Int = (lane % 4) + ((lane < 4 ? must : !must) ? 0 : 4);
				if(to == lane) continue;
				ps.d[i] = (d & ~0xFF) | to;
				// just move the counts over, recount() walking 39m notes again was a whole extra load lol
				account(ps.t[i], lane, -1);
				account(ps.t[i], to, 1);
			}
		}
		stamp++;
	}

	public function restore(list:Array<PackSec>, typeList:Array<String>, laneCounts:Array<Float>, p:Array<Int>, o:Array<Int>, total:Float)
	{
		secs = list;
		types = typeList;
		typeIds = new Map();
		lastType = null;
		for (i in 1...types.length) if(types[i] != null) typeIds.set(types[i], i);
		lanes = laneCounts;
		slotP = p;
		slotO = o;
		count = total;
		stamp++;
	}

	public function lanesDone()
		swapped = true;

	// grab the whole thing up front, growing by push with the gc off leaves every old buffer lying around
	public function reserve(s:Int, n:Int)
	{
		if(s < 0 || n <= 0) return;
		#if cpp
		var ps:PackSec = own(s);
		n += ps.t.length;
		cpp.NativeArray.reserve(ps.t, n);
		cpp.NativeArray.reserve(ps.d, n);
		cpp.NativeArray.reserve(ps.l, n);
		#end
	}

	public inline function sec(i:Int):PackSec
	{
		while(secs.length <= i) secs.push(new PackSec());
		return secs[i];
	}

	function own(i:Int):PackSec
	{
		var ps:PackSec = sec(i);
		if(ps != null && ps.shared)
		{
			ps = ps.copy();
			secs[i] = ps;
		}
		return ps;
	}

	// what the saver gets instead of copy(), sections are shared and only copied once someone edits one
	// copying 39m notes on the main thread just to save was dumb
	public function lend():NotePack
	{
		finish();
		var p:NotePack = new NotePack(cols);
		p.types = types.copy();
		p.typeIds = typeIds.copy();
		p.count = count;
		p.odds = odds.copy();
		p.secs = secs.copy();
		for (ps in secs) if(ps != null) ps.shared = true;
		return p;
	}

	public function giveBack()
	{
		for (ps in secs) if(ps != null) ps.shared = false;
	}

	var lastType:String = null;
	var lastId:Int = 0;
	function typeId(t:Dynamic):Int
	{
		if(t == null) return 0;
		if(Std.isOfType(t, Int))
		{
			// week 7 / psych 0.1-0.3 number types, same thing Song.convert does to them
			var n:Int = t;
			t = n >= 0 && n < objects.Note.defaultNoteTypes.length ? objects.Note.defaultNoteTypes[n] : null;
			if(t == null) return 0;
		}
		if(!Std.isOfType(t, String)) return -1;
		var s:String = t;
		// its the same type 99% of the time, skip the map
		if(s == lastType) return lastId;
		var id:Null<Int> = typeIds.get(s);
		if(id == null)
		{
			if(types.length >= 0x7FFFFF) return -1;
			id = types.length;
			types.push(s);
			typeIds.set(s, id);
		}
		lastType = s;
		lastId = id;
		return id;
	}

	public function note(s:Int, time:Float, lane:Int, len:Float, type:Dynamic):Void
	{
		var ty:Int = typeId(type);
		if(s < 0 || lane < 0 || lane > 0xFF || ty < 0 || Math.isNaN(time))
		{
			var n:Array<Dynamic> = [time, lane, len];
			if(type != null) n.push(type);
			odds.push({sec: s, data: n});
			return;
		}
		append(s, time, lane | (ty << 8), Math.isNaN(len) ? 0 : len);
	}

	public function odd(s:Int, data:Array<Dynamic>):Void
	{
		if(!fits(data))
		{
			odds.push({sec: s, data: data});
			return;
		}
		var len:Dynamic = data.length > 2 ? data[2] : null;
		append(s, data[0], Std.int(data[1]) | (typeId(data.length > 3 ? data[3] : null) << 8), len != null ? len : 0);
	}

	public function fits(data:Array<Dynamic>):Bool
	{
		if(data == null || data.length < 2 || data.length > 4) return false;
		var t:Dynamic = data[0];
		var l:Dynamic = data[1];
		if(!Std.isOfType(t, Float) || !Std.isOfType(l, Float)) return false;
		var lane:Float = l;
		if(lane < 0 || lane > 0xFF || lane != Math.ffloor(lane) || Math.isNaN((t:Float))) return false;
		if(data.length > 2 && data[2] != null && !Std.isOfType(data[2], Float)) return false;
		if(data.length > 3 && typeId(data[3]) < 0) return false;
		return true;
	}

	function append(s:Int, t:Float, d:Int, l:Float)
	{
		var ps:PackSec = own(s);
		var n:Int = ps.t.length;
		if(n > 0 && ps.t[n - 1] > t) ps.unsorted = true;
		ps.t.push(t);
		ps.d.push(d);
		ps.l.push(l);
		account(t, d & 0xFF, 1);
	}

	inline function account(t:Float, lane:Int, by:Int)
	{
		count += by;
		while(lanes.length <= lane) lanes.push(0);
		lanes[lane] += by;
		if(t >= 0)
		{
			var slot:Int = Std.int(t / SLOT_MS);
			var arr:Array<Int> = lane < cols ? slotP : slotO;
			while(arr.length <= slot) arr.push(0);
			arr[slot] += by;
		}
	}

	public function bf():Float
	{
		var n:Float = 0;
		for(i in 0...lanes.length) if(i < cols) n += lanes[i];
		return n;
	}

	public function recount()
	{
		count = 0;
		lanes = [];
		slotP = [];
		slotO = [];
		for (ps in secs) if(ps != null) for (i in 0...ps.t.length) account(ps.t[i], ps.d[i] & 0xFF, 1);
		stamp++;
	}

	public function setCols(v:Int)
	{
		if(v == cols) return;
		cols = v;
		recount();
	}

	public function finish()
	{
		for(k in 0...secs.length) if(secs[k] != null && secs[k].unsorted) own(k).sort();
	}

	// for drawing straight off the arrays, binary search needs it in order
	public function sorted(s:Int):PackSec
	{
		if(s < 0 || s >= secs.length) return null;
		var ps:PackSec = secs[s];
		if(ps == null || ps.t.length == 0) return null;
		if(ps.unsorted)
		{
			ps = own(s);
			ps.sort();
		}
		return ps;
	}

	public function take(s:Int):PackSec
	{
		if(s < 0 || s >= secs.length) return null;
		var ps:PackSec = secs[s];
		if(ps == null || ps.t.length == 0) return null;
		if(ps.unsorted)
		{
			ps = own(s);
			ps.sort();
		}
		secs[s] = new PackSec();
		for (i in 0...ps.t.length) account(ps.t[i], ps.d[i] & 0xFF, -1);
		return ps;
	}

	// section src copied on top of dst, gives back what dst was so undo can put it back
	public function repeatSec(src:Int, dst:Int, from:Float, to:Float, ratio:Float, swap:Int):PackSec
	{
		var old:PackSec = sec(dst);
		var ps:PackSec = old.copy();
		var s:PackSec = src >= 0 && src < secs.length ? secs[src] : null;
		if(s != null) for (i in 0...s.t.length)
		{
			var t:Float = to + (s.t[i] - from) * ratio;
			var d:Int = s.d[i];
			var lane:Int = d & 0xFF;
			if(swap > 0 && lane < swap * 2)
			{
				lane = (lane + swap) % (swap * 2);
				d = (d & ~0xFF) | lane;
			}
			var n:Int = ps.t.length;
			if(n > 0 && ps.t[n - 1] > t) ps.unsorted = true;
			ps.t.push(t);
			ps.d.push(d);
			ps.l.push(s.l[i] * ratio);
			account(t, lane, 1);
		}
		secs[dst] = ps;
		return old;
	}

	public function clearSec(k:Int, bf:Bool, opp:Bool):PackSec
	{
		var old:PackSec = sec(k);
		var ps:PackSec = new PackSec();
		for(i in 0...old.t.length)
		{
			var lane:Int = old.d[i] & 0xFF;
			if(lane < cols ? bf : opp)
			{
				account(old.t[i], lane, -1);
				continue;
			}
			ps.t.push(old.t[i]);
			ps.d.push(old.d[i]);
			ps.l.push(old.l[i]);
		}
		ps.unsorted = old.unsorted;
		secs[k] = ps;
		return old;
	}

	public function swapSec(k:Int, ps:PackSec):PackSec
	{
		var old:PackSec = sec(k);
		secs[k] = ps;
		return old;
	}

	// back in it goes, false if it doesnt fit
	public function put(s:Int, t:Float, lane:Int, len:Float, type:Dynamic):Bool
	{
		var ty:Int = typeId(type);
		if(s < 0 || lane < 0 || lane > 0xFF || ty < 0 || Math.isNaN(t)) return false;
		var ps:PackSec = own(s);
		var d:Int = lane | (ty << 8);
		var l:Float = Math.isNaN(len) ? 0 : len;
		var n:Int = ps.t.length;
		if(ps.unsorted || n == 0 || ps.t[n - 1] <= t)
		{
			ps.t.push(t);
			ps.d.push(d);
			ps.l.push(l);
		}
		else
		{
			var at:Int = ps.upper(t);
			ps.t.insert(at, t);
			ps.d.insert(at, d);
			ps.l.insert(at, l);
		}
		account(t, lane, 1);
		return true;
	}

	public function removeValue(s:Int, t:Float, lane:Int, len:Float, type:Dynamic):Bool
	{
		if(s < 0 || s >= secs.length || secs[s] == null) return false;
		var ps:PackSec = own(s);
		if(ps.unsorted) ps.sort();
		var ty:Null<Int> = type == null ? 0 : typeIds.get(Std.string(type));
		if(ty == null) return false;
		var d:Int = lane | (ty << 8);
		var i:Int = ps.lower(t - 0.001);
		while(i < ps.t.length && ps.t[i] <= t + 0.001)
		{
			if(ps.d[i] == d && Math.abs(ps.l[i] - (Math.isNaN(len) ? 0 : len)) < 0.001)
			{
				ps.t.splice(i, 1);
				ps.d.splice(i, 1);
				ps.l.splice(i, 1);
				account(t, lane, -1);
				return true;
			}
			i++;
		}
		return false;
	}

	public inline function typeOf(d:Int):String
		return types[d >>> 8];

	public function sectionData(s:Int):Array<Dynamic>
	{
		var out:Array<Dynamic> = [];
		if(s >= 0 && s < secs.length && secs[s] != null)
		{
			var ps:PackSec = secs[s];
			for (i in 0...ps.t.length)
			{
				var d:Int = ps.d[i];
				var n:Array<Dynamic> = [ps.t[i], d & 0xFF, ps.l[i]];
				if(d >>> 8 != 0) n.push(types[d >>> 8]);
				out.push(n);
			}
		}
		for(o in odds) if(o.sec == s) out.push(o.data);
		return out;
	}

	public function feed(b:NoteBuilder)
	{
		var hurt:Array<Bool> = [for (t in types) t != null && t.toLowerCase() == 'hurt note'];
		for (ps in secs)
		{
			if(ps == null) continue;
			for (i in 0...ps.t.length)
			{
				var d:Int = ps.d[i];
				if(hurt[d >>> 8])
				{
					b.dropped++;
					continue;
				}
				var lane:Int = d & 0xFF;
				b.add(ps.t[i], b.laneOf(lane, lane % 8 < 4), ps.l[i]);
			}
		}
		for (o in odds)
		{
			var n:Array<Dynamic> = o.data;
			if(n == null || n.length < 2) continue;
			if(Std.isOfType(n[3], String) && (n[3] : String).toLowerCase() == 'hurt note')
			{
				b.dropped++;
				continue;
			}
			var lane:Int = Std.int(n[1]);
			if(lane < 0) continue;
			var len:Float = n[2] != null ? n[2] : 0;
			b.add(n[0], b.laneOf(lane, lane % 8 < 4), Math.isNaN(len) ? 0 : len);
		}
	}

	public function copy():NotePack
	{
		var p:NotePack = new NotePack(cols);
		p.types = types.copy();
		p.typeIds = typeIds.copy();
		p.count = count;
		p.lanes = lanes.copy();
		p.slotP = slotP.copy();
		p.slotO = slotO.copy();
		p.odds = odds.copy();
		for(ps in secs) p.secs.push(ps != null ? ps.copy() : null);
		return p;
	}

	public function adapt(oldTimes:Array<Float>, newTimes:Array<Float>)
	{
		for (k in 0...secs.length)
		{
			if(secs[k] == null || secs[k].t.length == 0) continue;
			if(k + 1 >= oldTimes.length || k + 1 >= newTimes.length) continue;
			var ps:PackSec = own(k);
			var oa:Float = oldTimes[k], ob:Float = oldTimes[k + 1];
			var na:Float = newTimes[k], nb:Float = newTimes[k + 1];
			var ratio:Float = (nb - na) / (ob - oa);
			for (i in 0...ps.t.length)
			{
				var t:Float = ps.t[i];
				if(t <= 0) continue;
				var v:Float = (t - oa) * ratio + na;
				if(t >= oa && t < ob) v = Math.max(na, Math.min(nb, v));
				ps.t[i] = v;
			}
		}
		recount();
	}

	// keep every note inside its section, _cacheSections does this to sectionNotes too
	public function clamp(s:Int, lo:Float, hi:Float)
	{
		if(s < 0 || s >= secs.length || secs[s] == null) return;
		var ps:PackSec = own(s);
		if(ps.unsorted) ps.sort();
		var i:Int = 0;
		var moved:Bool = false;
		while(i < ps.t.length && ps.t[i] < lo)
		{
			ps.t[i++] = lo;
			moved = true;
		}
		i = ps.t.length - 1;
		while(i >= 0 && ps.t[i] >= hi - 0.000001)
		{
			ps.t[i--] = hi - 0.000001;
			moved = true;
		}
		if(moved) stamp++;
	}

	public function truncate(n:Int)
	{
		if(secs.length <= n) return;
		secs.resize(n);
		odds = odds.filter(o -> o.sec < n);
		recount();
	}
}

typedef OddNote = {sec:Int, data:Array<Dynamic>};

class PackSec
{
	public var t:Array<Float> = [];
	// lane in the low byte, type id above it
	public var d:Array<Int> = [];
	public var l:Array<Float> = [];
	public var unsorted:Bool = false;
	// a save is reading this one, dont touch it in place
	public var shared:Bool = false;

	public function new() {}

	public inline function length():Int
		return t.length;

	public function lower(v:Float):Int
	{
		var lo:Int = 0, hi:Int = t.length;
		while(lo < hi)
		{
			var m:Int = (lo + hi) >> 1;
			if(t[m] < v) lo = m + 1;
			else hi = m;
		}
		return lo;
	}

	public function upper(v:Float):Int
	{
		var lo:Int = 0, hi:Int = t.length;
		while(lo < hi)
		{
			var m:Int = (lo + hi) >> 1;
			if(t[m] <= v) lo = m + 1;
			else hi = m;
		}
		return lo;
	}

	public function sort()
	{
		unsorted = false;
		var n:Int = t.length;
		var idx:Array<Int> = [for (i in 0...n) i];
		var tt:Array<Float> = t;
		idx.sort((a, b) -> tt[a] < tt[b] ? -1 : (tt[a] > tt[b] ? 1 : a - b));
		var nt:Array<Float> = [];
		var nd:Array<Int> = [];
		var nl:Array<Float> = [];
		nt.resize(n);
		nd.resize(n);
		nl.resize(n);
		for(i in 0...n)
		{
			var j:Int = idx[i];
			nt[i] = t[j];
			nd[i] = d[j];
			nl[i] = l[j];
		}
		t = nt;
		d = nd;
		l = nl;
	}

	public function copy():PackSec
	{
		var c:PackSec = new PackSec();
		c.t = t.copy();
		c.d = d.copy();
		c.l = l.copy();
		c.unsorted = unsorted;
		return c;
	}
}
