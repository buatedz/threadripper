package states.editors.content;

import haxe.io.Bytes;
import backend.Song;
import notefield.Playfield;
import notefield.cache.BinCache;
import notefield.cache.BinCache.CacheEntry;
import notefield.cache.BinCache.BlockInfo;
import notefield.chart.ThrChart;
import notefield.native.Native;
import states.editors.content.NotePack.PackSec;
import states.editors.content.NotePack.PackSum;

class PackCache
{
	inline static var VERSION:Int = 2;
	inline static var BLOCK:Int = 32 << 20;
	inline static var LEVEL:Int = 1;
	inline static var REC:Int = 20;
	inline static var LINK:Int = 44;
	inline public static var MIN_NOTES:Float = 500000;

	static function keyOf(path:String):String
		return 'editpack|' + haxe.io.Path.withoutDirectory(path.split('\\').join('/')).toLowerCase();

	static function stampOf(path:String):String
	{
		var disk:String = ThrChart.diskPath(path);
		return 'v$VERSION|' + Native.fileSize(disk) + '|' + FileSystem.stat(disk).mtime.getTime();
	}

	public static function load(path:String, p:NotePack, ?onProgress:Float->Void):SwagSong
	{
		if(path == null || !FileSystem.exists(ThrChart.diskPath(path))) return null;
		var cache:BinCache = null;
		var e:CacheEntry = null;
		try {
			cache = Playfield.cacheFor(path);
			e = cache.find(keyOf(path), stampOf(path));
		} catch(x:Dynamic) {}
		if(e == null || e.blocks.length < 1) return null;

		var f:Int = Native.open(cache.path, Native.READ);
		if(f < 0) return null;
		var head:Dynamic = null;
		try {
			head = haxe.Json.parse(readBlock(f, e.blocks[0], null).toString());
		} catch(x:Dynamic) {
			Native.close(f);
			trace('editor cache head is busted, reading the chart instead: $x');
			return null;
		}
		Native.close(f);

		var sizes:Array<Dynamic> = head.sizes;
		var list:Array<PackSec> = [];
		for (v in sizes)
		{
			var n:Int = Std.int(v);
			var ps:PackSec = new PackSec();
			if(n > 0)
			{
				ps.t.resize(n);
				ps.d.resize(n);
				ps.l.resize(n);
			}
			list.push(ps);
		}

		var err:Dynamic = null;
		var next:Int = 1;
		var finished:Int = 0;
		var lock:sys.thread.Mutex = new sys.thread.Mutex();
		var done:sys.thread.Lock = new sys.thread.Lock();
		var blocks:Int = e.blocks.length;
		var workers:Int = Playfield.threads();
		if(workers > blocks - 1) workers = blocks - 1;
		for (w in 0...workers)
		{
			sys.thread.Thread.create(function() {
				var fh:Int = Native.open(cache.path, Native.READ);
				var raw:Bytes = null;
				while(fh >= 0)
				{
					lock.acquire();
					var k:Int = next++;
					var stop:Bool = err != null;
					lock.release();
					if(stop || k >= blocks) break;
					try {
						raw = readBlock(fh, e.blocks[k], raw);
						unpack(raw, e.blocks[k].raw, list);
					} catch(x:Dynamic) {
						lock.acquire();
						if(err == null) err = x;
						lock.release();
					}
					lock.acquire();
					finished++;
					if(onProgress != null) onProgress(finished / (blocks - 1));
					lock.release();
				}
				if(fh >= 0) Native.close(fh);
				else {
					lock.acquire();
					if(err == null) err = 'cant open ${cache.path}';
					lock.release();
				}
				done.release();
			});
		}
		for (w in 0...workers) done.wait();
		if(err != null)
		{
			trace('editor cache is busted, reading the chart instead: $err');
			return null;
		}

		link(list, head.links);
		var types:Array<String> = [for (t in (head.types : Array<Dynamic>)) t == null ? null : Std.string(t)];
		var lanes:Array<Float> = [for (v in (head.lanes : Array<Dynamic>)) (v : Float)];
		var sp:Array<Int> = [for (v in (head.slotP : Array<Dynamic>)) Std.int(v)];
		var so:Array<Int> = [for (v in (head.slotO : Array<Dynamic>)) Std.int(v)];
		p.restore(list, types, lanes, sp, so, head.count);
		p.odds = [for (o in (head.odds : Array<Dynamic>)) {sec: Std.int(o[0]), data: o[1]}];
		if(Std.int(head.cols) != p.cols) p.recount();
		return cast head.song;
	}

	public static function save(path:String, p:NotePack, song:SwagSong, ?onProgress:Float->Void)
	{
		if(path == null || p.count < MIN_NOTES || !FileSystem.exists(ThrChart.diskPath(path))) return;
		p.finish();

		var sizes:Array<Int> = [];
		var chunks:Array<Array<Int>> = [];
		var cur:Array<Int> = [];
		var curBytes:Float = 0;
		
		var homes:haxe.ds.ObjectMap<PackSum, Int> = new haxe.ds.ObjectMap();
		var links:haxe.io.BytesBuffer = new haxe.io.BytesBuffer();
		for (s in 0...p.secs.length)
		{
			var ps:PackSec = p.secs[s];
			var n:Int = ps != null ? ps.t.length : 0;
			var sum:PackSum = ps != null ? ps.sum : null;
			if(n > 0 && sum != null)
			{
				var home:Int = s;
				if(homes.exists(sum))
				{
					home = homes.get(sum);
					n = 0;
				}
				else homes.set(sum, s);
				links.addInt32(s);
				links.addInt32(home);
				links.addInt32(ps.swap);
				links.addDouble(ps.from);
				links.addDouble(ps.to);
				links.addDouble(ps.mul);
				links.addDouble(ps.lmul);
			}
			sizes.push(n);
			var at:Int = 0;
			while(at < n)
			{
				var room:Int = Std.int((BLOCK - curBytes - 12) / REC);
				if(room <= 0)
				{
					chunks.push(cur);
					cur = [];
					curBytes = 0;
					continue;
				}
				var take:Int = n - at < room ? n - at : room;
				cur.push(s);
				cur.push(at);
				cur.push(take);
				curBytes += 12 + take * REC;
				at += take;
			}
		}
		if(cur.length > 0) chunks.push(cur);

		var head:String = haxe.Json.stringify({
			song: song,
			odds: [for (o in p.odds) ([o.sec, o.data] : Array<Dynamic>)],
			types: p.types,
			sizes: sizes,
			links: haxe.crypto.Base64.encode(links.getBytes()),
			lanes: p.lanes,
			slotP: p.slotP,
			slotO: p.slotO,
			count: p.count,
			cols: p.cols
		});

		var jobs:Int = chunks.length + 1;
		var outs:Array<Bytes> = [for (_ in 0...jobs) null];
		var lens:Array<Int> = [for (_ in 0...jobs) 0];
		var raws:Array<Int> = [for (_ in 0...jobs) 0];
		var err:Dynamic = null;
		var next:Int = 0;
		var finished:Int = 0;
		var lock:sys.thread.Mutex = new sys.thread.Mutex();
		var done:sys.thread.Lock = new sys.thread.Lock();
		var workers:Int = Playfield.threads();
		if(workers > jobs) workers = jobs;
		for (w in 0...workers)
		{
			sys.thread.Thread.create(function() {
				while(true)
				{
					lock.acquire();
					var k:Int = next++;
					var stop:Bool = err != null;
					lock.release();
					if(stop || k >= jobs) break;
					try {
						var raw:Bytes = k == 0 ? Bytes.ofString(head) : pack(p, chunks[k - 1]);
						var out:Bytes = Bytes.alloc(raw.length + (raw.length >> 7) + 4096);
						var n:Int = Native.zstdEncode(raw, 0, raw.length, out, 0, LEVEL);
						if(n < 0) throw 'zstd said no';
						lock.acquire();
						outs[k] = out;
						lens[k] = n;
						raws[k] = raw.length;
						finished++;
						if(onProgress != null) onProgress(finished / jobs);
						lock.release();
					} catch(x:Dynamic) {
						lock.acquire();
						if(err == null) err = x;
						lock.release();
					}
				}
				done.release();
			});
		}
		for (w in 0...workers) done.wait();
		if(err != null)
		{
			trace('couldnt cache the chart for the editor: $err');
			return;
		}

		try Playfield.cacheFor(path).storeRaw(keyOf(path), stampOf(path), outs, lens, raws)
		catch(x:Dynamic) trace('couldnt cache the chart for the editor: $x');
	}

	static function link(list:Array<PackSec>, str:String)
	{
		if(str == null || str.length < 1) return;
		var b:Bytes = haxe.crypto.Base64.decode(str);
		for (i in 0...Std.int(b.length / LINK))
		{
			var o:Int = i * LINK;
			var s:Int = b.getInt32(o);
			var home:PackSec = list[b.getInt32(o + 4)];
			if(home.sum == null) home.sum = new PackSum();
			var ps:PackSec = home.view();
			ps.swap = b.getInt32(o + 8);
			ps.from = b.getDouble(o + 12);
			ps.to = b.getDouble(o + 20);
			ps.mul = b.getDouble(o + 28);
			ps.lmul = b.getDouble(o + 36);
			list[s] = ps;
		}
	}

	static function readBlock(f:Int, info:BlockInfo, into:Bytes):Bytes
	{
		var comp:Bytes = Bytes.alloc(info.comp);
		Native.readAt(f, info.offset, comp, 0, info.comp);
		if(into == null || into.length < info.raw) into = Bytes.alloc(info.raw);
		if(!Native.zstdDecode(comp, 0, info.comp, into, 0, info.raw)) throw 'zstd broke';
		return into;
	}

	static function pack(p:NotePack, list:Array<Int>):Bytes
	{
		var len:Int = 0;
		var i:Int = 0;
		while(i < list.length)
		{
			len += 12 + list[i + 2] * REC;
			i += 3;
		}
		var b:Bytes = Bytes.alloc(len);
		var o:Int = 0;
		i = 0;
		while(i < list.length)
		{
			var ps:PackSec = p.secs[list[i]];
			var at:Int = list[i + 1];
			var n:Int = list[i + 2];
			b.setInt32(o, list[i]);
			b.setInt32(o + 4, at);
			b.setInt32(o + 8, n);
			o += 12;
			floatsOut(ps.t, at, n, b, o);
			o += n * 8;
			intsOut(ps.d, at, n, b, o);
			o += n * 4;
			floatsOut(ps.l, at, n, b, o);
			o += n * 8;
			i += 3;
		}
		return b;
	}

	static function unpack(b:Bytes, len:Int, list:Array<PackSec>)
	{
		var o:Int = 0;
		while(o < len)
		{
			var s:Int = b.getInt32(o);
			var at:Int = b.getInt32(o + 4);
			var n:Int = b.getInt32(o + 8);
			o += 12;
			var ps:PackSec = list[s];
			if(ps == null || at < 0 || n < 0 || at + n > ps.t.length) throw 'editor cache chunk doesnt fit';
			floatsIn(b, o, ps.t, at, n);
			o += n * 8;
			intsIn(b, o, ps.d, at, n);
			o += n * 4;
			floatsIn(b, o, ps.l, at, n);
			o += n * 8;
		}
	}

	static inline function floatsOut(a:Array<Float>, at:Int, n:Int, b:Bytes, o:Int)
	{
		#if cpp
		if(n > 0) cpp.Stdlib.memcpy(cpp.NativeArray.address(b.getData(), o), cpp.NativeArray.address(a, at), n * 8);
		#else
		for (i in 0...n) b.setDouble(o + i * 8, a[at + i]);
		#end
	}

	static inline function intsOut(a:Array<Int>, at:Int, n:Int, b:Bytes, o:Int)
	{
		#if cpp
		if(n > 0) cpp.Stdlib.memcpy(cpp.NativeArray.address(b.getData(), o), cpp.NativeArray.address(a, at), n * 4);
		#else
		for (i in 0...n) b.setInt32(o + i * 4, a[at + i]);
		#end
	}

	static inline function floatsIn(b:Bytes, o:Int, a:Array<Float>, at:Int, n:Int)
	{
		#if cpp
		if(n > 0) cpp.Stdlib.memcpy(cpp.NativeArray.address(a, at), cpp.NativeArray.address(b.getData(), o), n * 8);
		#else
		for (i in 0...n) a[at + i] = b.getDouble(o + i * 8);
		#end
	}

	static inline function intsIn(b:Bytes, o:Int, a:Array<Int>, at:Int, n:Int)
	{
		#if cpp
		if(n > 0) cpp.Stdlib.memcpy(cpp.NativeArray.address(a, at), cpp.NativeArray.address(b.getData(), o), n * 4);
		#else
		for (i in 0...n) a[at + i] = b.getInt32(o + i * 4);
		#end
	}
}
