package states.editors.content;

import sys.thread.Thread;
import notefield.chart.ThrWriter;
import notefield.chart.ThrWriter.ThrPart;
import notefield.chart.ChartLoader;

// saves on a thread so big charts dont freeze everything
class ChartSaver
{
	public var path:String;
	public var format:String;
	public var done:Bool = false;
	public var error:String = null;
	public var status:String = 'Saving...';
	public var parts:Int = 1;

	public var method:String = 'Deflate';
	public var level:String = 'Normal';
	public var perFile:String = '4M';
	public var filter:Bool = true;
	public var bundle:Bool = false;

	public var thr:ThrWriter;
	var song:Dynamic;
	var from:String;
	// the notes, song.notes only has empty sections when this is set
	var pack:NotePack;

	public function new(path:String, format:String, song:Dynamic, ?from:String, ?pack:NotePack)
	{
		this.path = path;
		this.format = format;
		this.song = song;
		this.pack = pack;
		this.from = from != null ? from.replace('\\', '/') : null;
	}

	public function start()
	{
		Thread.create(function() {
			try {
				var dir:String = haxe.io.Path.directory(path);
				if(dir.length > 0 && !FileSystem.exists(dir)) FileSystem.createDirectory(dir);

				switch(format)
				{
					case '.thr': saveThr();
					case 'Compressed JSON': if(pack != null) writeStream(false) else writeText(haxe.Json.stringify(song));
					default: if(pack != null) writeStream(true) else writeText(PsychJsonPrinter.print(song, ['sectionNotes', 'events']));
				}
				// saving changes the file so the old editor cache is dead, just write a new one, we have the notes right here
				if((format != '.thr' || parts == 1) && pack != null && pack.count >= PackCache.MIN_NOTES)
				{
					status = 'Caching chart...';
					try PackCache.save(path, pack, song) catch(e:Dynamic) trace('saved fine, editor cache didnt: $e');
				}
			} catch(e:Dynamic) {
				error = Std.string(e);
				try FileSystem.deleteFile(path + '.saving') catch(_:Dynamic) {}
			}
			song = null;
			pack = null;
			done = true;
		});
	}

	public function progress():Float
		return thr != null ? thr.progress() : -1;

	public function text():String
		return (thr != null && thr.status != null) ? thr.status : status;

	function writeText(s:String)
	{
		status = 'Writing file...';
		var tmp:String = path + '.saving';
		File.saveContent(tmp, s);
		if(FileSystem.exists(path)) FileSystem.deleteFile(path);
		FileSystem.rename(tmp, path);
	}

	// sections get a placeholder, then the notes get written in where it was, section by section
	// building one giant string for 39m notes is how you run out of ram
	function writeStream(pretty:Bool)
	{
		status = 'Writing file...';
		var secs:Array<Dynamic> = song.notes;
		for(k => sec in secs) sec.sectionNotes = '@@thrnotes$k@@';
		var text:String = pretty ? PsychJsonPrinter.print(song, ['sectionNotes', 'events']) : haxe.Json.stringify(song);
		for (sec in secs) sec.sectionNotes = [];

		var tmp:String = path + '.saving';
		var out:sys.io.FileOutput = File.write(tmp, true);
		try {
			var re:EReg = ~/"@@thrnotes([0-9]+)@@"/;
			var rest:String = text;
			var sep:String = pretty ? ',\n\t\t\t\t' : ',';
			while(re.match(rest))
			{
				out.writeString(re.matchedLeft());
				var k:Int = Std.parseInt(re.matched(1));
				var ps:NotePack.PackSec = k < pack.secs.length && pack.secs[k] != null ? pack.secs[k].flat() : null;
				var odd:Array<Dynamic> = [for (o in pack.odds) if(o.sec == k) o.data];
				var has:Bool = (ps != null && ps.t.length > 0) || odd.length > 0;
				var sb:StringBuf = new StringBuf();
				sb.add(pretty && has ? '[\n\t\t\t\t' : '[');
				var first:Bool = true;
				if(ps != null) for (i in 0...ps.t.length)
				{
					if(!first) sb.add(sep);
					first = false;
					var d:Int = ps.d[i];
					sb.add('[');
					sb.add(num(ps.t[i]));
					sb.add(',');
					sb.add(d & 0xFF);
					sb.add(',');
					sb.add(num(ps.l[i]));
					var ty:String = pack.typeOf(d);
					if(ty != null)
					{
						sb.add(',');
						sb.add(haxe.Json.stringify(ty));
					}
					sb.add(']');
					// dont let one fat section sit in memory as a string
					if(i & 0xFFFF == 0xFFFF)
					{
						out.writeString(sb.toString());
						sb = new StringBuf();
					}
				}
				for (n in odd)
				{
					if(!first) sb.add(sep);
					first = false;
					sb.add(haxe.Json.stringify(n));
				}
				sb.add(pretty && has ? '\n\t\t\t]' : ']');
				out.writeString(sb.toString());
				rest = re.matchedRight();
			}
			out.writeString(rest);
			out.close();
		} catch(e:Dynamic) {
			out.close();
			throw e;
		}
		if(FileSystem.exists(path)) FileSystem.deleteFile(path);
		FileSystem.rename(tmp, path);
	}

	static inline function num(v:Float):String
		return Math.isFinite(v) ? Std.string(v) : 'null';

	function saveThr()
	{
		thr = new ThrWriter();
		thr.method = method;
		thr.level = level;
		thr.perFile = perFile;
		thr.filter = filter;
		thr.threads = notefield.Playfield.threads();

		var name:String = from != null ? haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(from)) : Paths.formatToSongPath(song.song);
		var list:Array<ThrPart> = bundle && from != null ? splitParts() : null;
		if(list == null) list = [{name: name, song: song}];
		if(pack != null) for (p in list) if(p.song == song)
		{
			var pk:NotePack = pack;
			// writer reads the packed arrays itself, only the odd ones go through notes()
			var odd:Map<Int, Array<Dynamic>> = new Map();
			for (o in pk.odds)
			{
				var a:Array<Dynamic> = odd.get(o.sec);
				if(a == null) odd.set(o.sec, a = []);
				a.push(o.data);
			}
			p.raw = k -> k < pk.secs.length && pk.secs[k] != null ? pk.secs[k].flat() : null;
			p.rawTypes = pk.types;
			p.notes = k -> odd.get(k);
			p.count = pk.count + pk.odds.length;
		}
		parts = list.length;
		thr.write(path, list);
	}

	// every chart json next to this one, same order as the old engine
	function splitParts():Array<ThrPart>
	{
		var dir:String = haxe.io.Path.directory(from);
		var me:String = haxe.io.Path.withoutDirectory(from).toLowerCase();
		if(!FileSystem.exists(dir)) return null;

		var files:Array<String> = [];
		for(f in FileSystem.readDirectory(dir))
		{
			var low:String = f.toLowerCase();
			if(low.endsWith('.json') && !low.startsWith('dialogue') && ChartLoader.isChart(f)) files.push(f);
		}
		if(files.length < 2) return null;

		var found:Bool = false;
		for (f in files) if(f.toLowerCase() == me) found = true;
		if(!found) return null;

		files.sort(natural);
		var list:Array<ThrPart> = [];
		for(f in files)
		{
			var nm:String = haxe.io.Path.withoutExtension(f);
			if(f.toLowerCase() == me)
			{
				list.push({name: nm, song: song});
				continue;
			}

			status = 'Reading $f...';
			var root:Dynamic = haxe.Json.parse(File.getContent(dir + '/' + f));
			var s:Dynamic = (root.song != null && !Std.isOfType(root.song, String)) ? root.song : root;
			if(s == null || s.notes == null) continue; // not a chart lol
			list.push({name: nm, song: s});
		}
		return list.length > 1 ? list : null;
	}

	static function natural(a:String, b:String):Int
	{
		var x:String = a.toLowerCase();
		var y:String = b.toLowerCase();
		var i:Int = 0;
		var j:Int = 0;
		while(i < x.length && j < y.length)
		{
			var c:Int = x.charCodeAt(i);
			var d:Int = y.charCodeAt(j);
			if(digit(c) && digit(d))
			{
				var si:Int = i;
				var sj:Int = j;
				while(i < x.length && digit(x.charCodeAt(i))) i++;
				while(j < y.length && digit(y.charCodeAt(j))) j++;
				var na:Float = Std.parseFloat(x.substring(si, i));
				var nb:Float = Std.parseFloat(y.substring(sj, j));
				if(na != nb) return na < nb ? -1 : 1;
				continue;
			}
			if(c != d) return c < d ? -1 : 1;
			i++;
			j++;
		}
		return (x.length - i) - (y.length - j);
	}

	static inline function digit(c:Int):Bool
		return c >= '0'.code && c <= '9'.code;
}
