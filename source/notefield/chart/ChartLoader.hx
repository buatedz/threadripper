package notefield.chart;

import notefield.cache.BinCache;
import notefield.cache.BinCache.CacheEntry;

// andre nicholas junior i never let you use my notefield remove it NOWWW wwwwww
class ChartLoader
{
	public static var status:String = null;
	public static var progress:Float = -1;

	public static var notesRead:Float = 0;
	public static var notesTotal:Float = 0;
	static var layered:Bool = false;
	static var notesBefore:Float = 0;

	public static function noteCount():Float
		return notesBefore + notesRead;

	// split charts dont know their full total till the last one is read
	public static function setTotal(n:Float)
		if(!layered) notesTotal = n;

	public static function setCount(n:Float)
	{
		notesBefore = 0;
		notesTotal = 0;
		notesRead = n;
	}

	public static function isChart(file:String):Bool
	{
		var lower:String = file.toLowerCase();
		if (!(StringTools.endsWith(lower, '.json') || ThrChart.isThr(lower))) return false;
		var base:String = haxe.io.Path.withoutExtension(lower);
		return !(base == 'events' || StringTools.endsWith(base, '-events') || StringTools.endsWith(base, '-metadata') || base == 'metadata');
	}

	// every chart in the folder, main one first. .thr beats json
	public static function splitFiles(main:String):Array<String>
	{
		var out:Array<String> = [main];
		var disk:String = ThrChart.diskPath(main).split('\\').join('/');
		var dir:String = haxe.io.Path.directory(disk);
		// main can be spelled differently than dir + name, so match by name or it gets loaded twice lmao
		var mainBase:String = haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(disk)).toLowerCase();
		var mainPart:Int = ThrChart.partOf(main);
		var mainThr:Bool = ThrChart.isThr(main);
		try {
			var names:Array<String> = sys.FileSystem.readDirectory(dir);
			names.sort((a, b) -> Reflect.compare(a.toLowerCase(), b.toLowerCase()));
			var thrs:Map<String, Bool> = new Map();
			var packed:Map<String, Array<String>> = new Map();
			for (n in names) if(ThrChart.isThr(n)) {
				thrs.set(haxe.io.Path.withoutExtension(n).toLowerCase(), true);
				// bundles hold the other split jsons too, skip those or every note counts twice
				var pn:Array<String> = ThrChart.partNames(dir + '/' + n);
				packed.set(n, pn);
				for (x in pn) if (x != '') thrs.set(x, true);
			}
			for(n in names) {
				if (!isChart(n) || StringTools.startsWith(n.toLowerCase(), 'dialogue')) continue;
				var p:String = dir + '/' + n;
				if(sys.FileSystem.isDirectory(p)) continue;
				var base:String = haxe.io.Path.withoutExtension(n).toLowerCase();
				if(!ThrChart.isThr(n)) {
					if (!thrs.exists(base) && base != mainBase) out.push(p);
					continue;
				}
				var pn:Array<String> = packed.get(n);
				for(i in 0...ThrChart.partCount(p)) {
					if(base == mainBase && i == mainPart) continue;
					// bundles get named after the song too, its only a dupe if main is the loose json
					if(!mainThr && base != mainBase && pn != null && i < pn.length && pn[i] == mainBase) continue;
					out.push(i == 0 ? p : p + '#' + (i + 1));
				}
			}
		} catch(e:Dynamic) {
			trace('couldnt list split charts in $dir: $e');
		}
		return out;
	}

	public static function stampOf(path:String):String
	{
		var date:Float = 0;
		var disk:String = ThrChart.diskPath(path);
		try date = sys.FileSystem.stat(disk).mtime.getTime() catch(e:Dynamic) {}
		return notefield.native.Native.fileSize(disk) + ':' + date;
	}

	public static function read(path:String):JsonChart.ChartResult
	{
		var lower:String = path.toLowerCase();
		status = 'reading chart';
		progress = 0;
		notesRead = 0;
		var report:Float->Void = p -> progress = p;
		var r:JsonChart.ChartResult = null;
		if(ThrChart.isThr(lower)) r = ThrChart.load(path, report);
		else r = JsonChart.load(path, report);
		status = null;
		progress = -1;
		return r;
	}

	static function readLayered(paths:Array<String>):JsonChart.ChartResult
	{
		var meta:ChartMeta = null;
		var builder:NoteBuilder = null;
		var parts:Array<ChartMeta.SplitPart> = [];
		var dropped:Float = 0;
		for (i in 0...paths.length) {
			var r:JsonChart.ChartResult = null;
			try {
				r = read(paths[i]);
				checkKeys(r.meta.keys, null);
				if(meta != null && r.meta.keys != meta.keys) throw 'its ${r.meta.keys}k but the first one is ${meta.keys}k';
			} catch(e:Dynamic) {
				// one busted chart shouldnt kill the whole song
				if (i == 0) throw e;
				trace('skipped split chart ${paths[i]}: $e');
				continue;
			}
			notesBefore += r.meta.notes;
			notesRead = 0;
			dropped += r.builder.dropped;
			if(r.meta.entries > 0) parts.push({speed: r.meta.speed, bpm: r.meta.bpm, startMs: r.meta.firstMs, endMs: r.meta.lastMs});
			if(builder == null) {
				meta = r.meta;
				builder = r.builder;
				continue;
			}
			for (l in 0...builder.laneCount) builder.lanes[l].takeFrom(r.builder.lanes[l]);
		}
		builder.dropped = dropped;
		builder.finish();
		meta.measure(builder);
		meta.parts = parts;
		meta.format = 'layered split (' + paths.length + ' charts)';
		return {meta: meta, builder: builder};
	}

	static function checkKeys(keys:Int, e:CacheEntry):CacheEntry
	{
		if(keys > ExtraKeys.MAX_KEYS) throw '$keys key chart, it only goes up to ${ExtraKeys.MAX_KEYS}k';
		return e;
	}

	// editor chart straight from memory
	public static function fromSong(song:Dynamic, ?stash:Array<Array<Dynamic>>, ?more:NoteBuilder->Void):JsonChart.ChartResult
	{
		status = 'reading chart';
		var meta:ChartMeta = new ChartMeta();
		meta.format = 'psych 1.0 json';
		meta.song = song.song != null ? Std.string(song.song) : '';
		meta.bpm = song.bpm != null ? song.bpm : 100;
		meta.speed = song.speed != null ? song.speed : 1;
		var keys:Int = ExtraKeys.count(song);
		meta.keys = keys;
		var b:NoteBuilder = new NoteBuilder(keys);
		var secs:Array<Dynamic> = song.notes;
		for(i in 0...secs.length) {
			var list:Array<Dynamic> = stash != null && i < stash.length ? stash[i] : secs[i].sectionNotes;
			if(list == null) continue;
			for(n in list) {
				if(n == null) continue;
				if(Std.isOfType(n[3], String) && (n[3] : String).toLowerCase() == 'hurt note') {
					b.dropped++;
					continue;
				}
				var lane:Int = Std.int(n[1]);
				var len:Float = n[2] != null ? n[2] : 0;
				b.add(n[0], b.laneOf(lane, lane % (keys * 2) < keys), Math.isNaN(len) ? 0 : len);
			}
		}
		if(more != null) more(b);
		b.finish();
		meta.measure(b);
		setCount(meta.notes);
		status = null;
		return {meta: meta, builder: b};
	}

	public static function stampOfAll(paths:Array<String>):String
		return paths.length == 1 ? stampOf(paths[0]) : [for (p in paths) haxe.io.Path.withoutDirectory(p) + '=' + stampOf(p)].join('|');

	public static function entryFor(cache:BinCache, key:String, paths:Array<String>, threads:Int):CacheEntry
	{
		var stamp:String = stampOfAll(paths);
		var hit:CacheEntry = cache.find(key, stamp);
		if (hit != null) {
			setCount(hit.meta.notes);
			return checkKeys(hit.keys, hit);
		}
		setCount(0);
		layered = paths.length > 1;
		var r = paths.length == 1 ? read(paths[0]) : readLayered(paths);
		checkKeys(r.meta.keys, null);
		setCount(r.meta.notes);
		status = 'making cache';
		var e:CacheEntry = cache.store(key, stamp, r.meta, r.builder, threads);
		status = null;
		return e;
	}
}
