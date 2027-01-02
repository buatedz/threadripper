package notefield;

import notefield.cache.BinCache;
import notefield.cache.BinCache.CacheEntry;
import notefield.chart.ChartLoader;
import notefield.play.Lanes;
import notefield.play.NoteLayer;
import notefield.play.NoteSkin;
import notefield.play.NoteStore;
import notefield.play.NoteBlock;
import notefield.play.NoteBlock.LaneData;
import objects.Character;
import backend.Song;

// no Note objects in here, they were too slow lmao
class Playfield
{
	public static var cache:BinCache;

	// unsaved editor charts play straight from memory
	public static var memEntry:CacheEntry = null;
	public static var stash:Array<Array<Dynamic>> = null;
	static var pending:Dynamic = null;
	// the editor keeps its notes packed, this adds them to the builder
	static var pendingMore:notefield.chart.NoteBuilder->Void = null;

	public var store:NoteStore;
	public var layer:NoteLayer;

	public var chartNotesPassed:Float = 0;
	public var oppChartNotesPassed:Float = 0;
	public var chartNPS:Float = 0;
	public var oppChartNPS:Float = 0;
	public var chartMaxNPS:Float = 0;
	public var oppChartMaxNPS:Float = 0;

	var game:PlayState;
	var seen:Array<Float> = [];
	var statsTxt:FlxText;
	var oppTxt:FlxText;
	var playerTxt:FlxText;

	// first note nobody judged yet per lane (block, index)
	var curB:Array<Int> = [];
	var curI:Array<Int> = [];
	var holdEnd:Array<Float> = [];
	var skipBefore:Float = Math.NEGATIVE_INFINITY;
	var pl:LaneData;
	var wasBot:Bool;

	public static function threads():Int
	{
		if(ClientPrefs.data.noteLoadThreads > 0) return ClientPrefs.data.noteLoadThreads;
		var n:Null<Int> = Std.parseInt(Sys.getEnv('NUMBER_OF_PROCESSORS'));
		if (n == null || n < 1) n = 4;
		return n > 16 ? 16 : n;
	}

	// each song gets its own cache: data/<song>/<song>-cache.thrc
	public static function cacheFor(chart:String):BinCache
	{
		var dir:String = haxe.io.Path.directory(notefield.chart.ThrChart.diskPath(chart).split('\\').join('/'));
		if(dir.length > 0 && !sys.FileSystem.exists(dir)) sys.FileSystem.createDirectory(dir);
		var file:String = (dir.length > 0 ? dir + '/' : '') + haxe.io.Path.withoutDirectory(dir) + '-cache.thrc';
		if(cache == null || cache.path != file) cache = new BinCache(file);
		return cache;
	}

	// builds the cache, fine to run off the main thread
	public static function prepare(path:String)
	{
		var file:String = path.split('\\').join('/');
		var files:Array<String> = ClientPrefs.data.runSplitCharts ? ChartLoader.splitFiles(file) : [file];
		// file name only, move the folder around all you want
		var key:String = haxe.io.Path.withoutDirectory(file).toLowerCase() + (files.length > 1 ? '|layered' : '');
		return ChartLoader.entryFor(cacheFor(file), key, files, threads());
	}

	// yoink the notes so playstate doesnt make a Note for every single one
	public static function fromEditor(song:Dynamic, ?more:notefield.chart.NoteBuilder->Void)
	{
		pendingMore = more;
		var secs:Array<Dynamic> = song.notes;
		stash = [];
		for (sec in secs) {
			stash.push(sec.sectionNotes);
			sec.sectionNotes = [];
		}
		pending = song;
		memEntry = null;
	}

	public static inline function hasPending():Bool
		return pending != null;

	// loading screen thread goes brrr
	public static function buildPending()
	{
		var song:Dynamic = pending;
		pending = null;
		if(song == null) return;
		// no folder yet?? use the one it'll get
		var where:String = Song.chartPath;
		if(where == null) where = Paths.getSharedPath('data/' + Paths.formatToSongPath(Std.string(song.song)) + '/chart.json');
		var c:BinCache = cacheFor(where);
		var r = ChartLoader.fromSong(song, stash, pendingMore);
		pendingMore = null;
		ChartLoader.status = 'making cache';
		memEntry = c.store('editor-chart', Std.string(Date.now().getTime()), r.meta, r.builder, threads());
		ChartLoader.status = null;
	}

	// give the notes back, or pass null and forget about them
	public static function giveBack(song:Dynamic)
	{
		if(stash != null && song != null && song.notes != null) {
			var secs:Array<Dynamic> = song.notes;
			for (i in 0...secs.length) if(i < stash.length) secs[i].sectionNotes = stash[i];
		}
		stash = null;
		memEntry = null;
		pending = null;
		pendingMore = null;
	}

	public function new(game:PlayState, path:String)
	{
		this.game = game;
		var entry = path == null ? memEntry : prepare(path);
		if(entry == null) throw 'no chart to play';
		// songSpeed doesnt exist yet here, cool
		var spd:Float = PlayState.SONG.speed;
		switch (ClientPrefs.getGameplaySetting('scrolltype')) {
			case 'multiplicative': spd *= ClientPrefs.getGameplaySetting('scrollspeed');
			case 'constant': spd = ClientPrefs.getGameplaySetting('scrollspeed');
		}
		store = new NoteStore(cache, entry, mergeFor(spd));
		var mode:String = ClientPrefs.data.noteStreamMode;
		// auto = only charts too fat for one block
		if (mode == 'On' || (mode == 'Auto' && entry.blocks.length > 1)) store.startStream(Math.max(0, Conductor.songPosition), ClientPrefs.data.noteStreamAhead * 1000);
		else store.loadAll();

		var down:Bool = ClientPrefs.data.downScroll;
		var middle:Bool = ClientPrefs.data.middleScroll;
		var splashes:Bool = ClientPrefs.data.splashAlpha > 0;
		var keys:Int = store.keys;
		layer = new NoteLayer(store, new NoteSkin(keys, splashes));
		for (side in 0...2) for(k in 0...keys) layer.strumX.push(keys == 4 ? Lanes.strumX(k, side, middle) : ExtraKeys.strumX(keys, k, side, middle));
		layer.downscroll = down;
		layer.strumY = down ? FlxG.height - 150 : 50;
		layer.farY = down ? 0 : FlxG.height;
		layer.nearY = down ? FlxG.height : 0;
		layer.pxPerMs = 0.45 * game.songSpeed;
		layer.skipPx = ClientPrefs.data.noteDrawSkip;
		layer.smooth = ClientPrefs.data.antialiasing;
		layer.showOpponent = ClientPrefs.data.opponentStrums;
		layer.setOpponentAlpha(middle ? 0.35 : 1);
		layer.stepMs = Conductor.stepCrochet;
		layer.splashPlayer = splashes;
		layer.splashOpp = splashes;
		layer.cameras = [game.camHUD];
		game.noteGroup.add(layer);

		for (l in 0...store.laneCount) {
			seen.push(Math.NEGATIVE_INFINITY);
			curB.push(0);
			curI.push(0);
			holdEnd.push(Math.NEGATIVE_INFINITY);
		}
		wasBot = game.cpuControlled;

		if (ClientPrefs.data.showNoteStats) {
			statsTxt = new FlxText(10, 0, 460, '', 16);
			statsTxt.setFormat(Paths.font('jetbrains.ttf'), 16, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
			statsTxt.borderSize = 1.25;
			statsTxt.cameras = [game.camHUD];
			game.add(statsTxt);
		}

		var prefs = ClientPrefs.data;
		if (prefs.showOppStats && !prefs.hideHud && (prefs.showNoteCount || prefs.showNPS)) {
			oppTxt = sideTxt(10, LEFT);
			playerTxt = sideTxt(FlxG.width - 610, RIGHT);
		}
	}

	static function mergeFor(speed:Float):Float
		return speed > 0 ? ClientPrefs.data.noteStackMerge / (0.45 * speed) : 0;

	public function update(elapsed:Float, time:Float):Void
	{
		store.songTime = time;
		store.frame++;

		var bot:Bool = game.cpuControlled;
		layer.manual = !bot;
		if(bot) skipTo(time);
		else if(!game.endingSong) play(elapsed, time);
		if(bot != wasBot) {
			wasBot = bot;
			if(!bot) game.updateScore(false, false);
		}

		layer.pxPerMs = 0.45 * game.songSpeed;
		store.mergeMs = mergeFor(game.songSpeed); // only blocks decoded after this, whatever
		layer.stepMs = Conductor.stepCrochet;
		layer.render(time);

		sing(time, bot);
		stats(time, bot);
	}

	function play(elapsed:Float, time:Float):Void
	{
		var keys:Int = store.keys;
		var late:Float = time - Conductor.safeZoneOffset;
		var binds:Array<String> = @:privateAccess game.keysArray;
		for(k in 0...keys) {
			var l:Int = keys + k;
			var down:Bool = k < binds.length && Controls.instance.pressed(binds[k]);
			layer.pressed[l] = down;

			if(holdEnd[l] > time) {
				if(down) {
					if(game.boyfriend != null) game.boyfriend.holdTimer = 0;
					game.health += 0.023 * game.healthGain * elapsed * 1000 * game.playbackRate / Conductor.stepCrochet;
				} else {
					// let go too early, we'll let it slide
					if(holdEnd[l] - time > Conductor.stepCrochet) miss(k, 1);
					holdEnd[l] = Math.NEGATIVE_INFINITY;
					layer.hitLen[l] = 0;
				}
			}

			var n:Int = 0;
			while(peek(l) < late) {
				var j:Int = pl.lowerBound(late);
				n += j - curI[l];
				curI[l] = j;
			}
			if(n > 0) miss(k, n);
		}
	}

	// next note nobody judged in this lane, lane data goes in pl
	function peek(l:Int):Float
	{
		var blocks:Array<NoteBlock> = store.blocks;
		while(curB[l] < blocks.length) {
			var b:NoteBlock = blocks[curB[l]];
			var lanes:Array<LaneData> = b.lanes;
			if (lanes == null) {
				// stream already threw it out, nothing to judge
				if(b.endMs < store.songTime - 2000) {
					curB[l]++;
					curI[l] = 0;
					continue;
				}
				return Math.POSITIVE_INFINITY;
			}
			pl = lanes[l];
			if (curI[l] == 0 && skipBefore > b.startMs) curI[l] = pl.lowerBound(skipBefore);
			if(curI[l] < pl.n) return pl.times[curI[l]];
			curB[l]++;
			curI[l] = 0;
		}
		return Math.POSITIVE_INFINITY;
	}

	public function skipTo(t:Float):Void
	{
		skipBefore = t;
		layer.skipBefore = t;
		var b:Int = store.blockAt(t);
		for(l in store.keys...store.laneCount) {
			curB[l] = b;
			curI[l] = 0;
		}
	}

	public function press(k:Int, pos:Float):Bool
	{
		var l:Int = store.keys + k;
		if(l >= store.laneCount || game.strumsBlocked[k] == true) return false;
		layer.pressT[l] = pos;
		var t:Float = peek(l);
		if(Math.abs(t - pos) > Conductor.safeZoneOffset) return false;

		var len:Float = pl.lens != null ? pl.lens[curI[l]] : 0;
		curI[l]++;
		layer.hits[l].push(t);
		layer.hitT[l] = pos;
		layer.hitLen[l] = len > 0 ? t + len - pos : 0;
		holdEnd[l] = len > 0 ? t + len : Math.NEGATIVE_INFINITY;

		if(game.combo < 2147483647) game.combo++; // no more 9999 cap, just dont wrap negative
		var r:backend.Rating = @:privateAccess game.popUpScore(null, Math.abs(t - pos + ClientPrefs.data.ratingOffset));
		if(r.noteSplash) layer.splashT[l] = pos;
		game.health += 0.023 * game.healthGain;

		var ch:Character = game.boyfriend;
		if(ch != null) {
			ch.playAnim(ExtraKeys.sing(store.keys, k), true);
			ch.holdTimer = 0;
		}
		game.callOnLuas('goodNoteHit', [-1, k, '', false]);
		game.codenameHit(null, k, true, false);
		return true;
	}

	// a bunch of notes flew by this frame, count em all at once
	function miss(k:Int, n:Int):Void
	{
		if(game.instakillOnMiss) {
			game.vocals.volume = 0;
			game.opponentVocals.volume = 0;
			@:privateAccess game.doDeathCheck(true);
		}
		var last:Int = game.combo;
		game.combo = 0;
		game.health -= 0.1 * n * game.healthLoss;
		game.songScore -= 10 * n;
		game.songMisses += n;
		game.totalPlayed += n;
		game.RecalculateRating(true);

		var ch:Character = game.boyfriend;
		if(ch != null && ch.hasMissAnimations) {
			ch.playAnim(ExtraKeys.sing(store.keys, k) + 'miss', true);
			if(last > 5 && game.gf != null && game.gf.hasAnimation('sad')) {
				game.gf.playAnim('sad');
				game.gf.specialAnim = true;
			}
		}
		game.vocals.volume = 0;
		game.callOnLuas('noteMiss', [-1, k, '', false]);
		game.codenameMiss(null, k);
	}

	function sing(t:Float, bot:Bool):Void
	{
		var keys:Int = store.keys;
		for (l in 0...(bot ? store.laneCount : keys)) {
			var hit:Float = store.lastBefore(l, t);
			var len:Float = store.lastLen;
			var holding:Bool = len > 0 && hit + len > t;
			if (hit <= seen[l] && !holding) continue;
			var fresh:Bool = hit > seen[l];
			seen[l] = hit;
			var ch:Character = l < keys ? game.dad : game.boyfriend;
			if(ch == null) continue;
			if (fresh) {
				if(l < keys && game.songName != 'tutorial') game.camZooming = true;
				ch.playAnim(ExtraKeys.sing(keys, l % keys), true);
				game.callOnLuas(l < keys ? 'opponentNoteHit' : 'goodNoteHit', [-1, l % keys, '', false]);
				game.codenameHit(null, l % keys, l >= keys, l < keys);
			}
			ch.holdTimer = 0;
		}
	}

	function stats(t:Float, bot:Bool):Void
	{
		chartNotesPassed = store.passed(t, NoteStore.PLAYER);
		oppChartNotesPassed = store.passed(t, NoteStore.OPP);
		chartNPS = chartNotesPassed - store.passed(t - 1000, NoteStore.PLAYER);
		oppChartNPS = oppChartNotesPassed - store.passed(t - 1000, NoteStore.OPP);
		if(chartNPS > chartMaxNPS) chartMaxNPS = chartNPS;
		if(oppChartNPS > oppChartMaxNPS) oppChartMaxNPS = oppChartNPS;

		game.setOnScripts('chartNotesPassed', chartNotesPassed);
		game.setOnScripts('oppChartNotesPassed', oppChartNotesPassed);
		game.setOnScripts('chartNPS', chartNPS);
		game.setOnScripts('oppChartNPS', oppChartNPS);
		game.setOnScripts('chartMaxNPS', chartMaxNPS);
		game.setOnScripts('oppChartMaxNPS', oppChartMaxNPS);
		game.setOnScripts('chartNotesLoaded', store.chartNotesLoaded);
		luaVars();

		if(oppTxt != null) {
			if(game.scoreTxt != null && game.scoreTxt.visible) game.scoreTxt.visible = false;
			var o:String = statLine('Opp ', oppChartNotesPassed, store.totals[NoteStore.OPP], oppChartNPS, oppChartMaxNPS, '\n');
			var p:String = statLine('Player ', chartNotesPassed, store.totals[NoteStore.PLAYER], chartNPS, chartMaxNPS, '\n');
			if(oppTxt.text != o) oppTxt.text = o;
			if(playerTxt.text != p) playerTxt.text = p;
			// under the strums, or above them on downscroll
			var y:Float = ClientPrefs.data.downScroll ? layer.strumY - oppTxt.height - 10 : layer.strumY + 135;
			oppTxt.y = playerTxt.y = y;
		} else if(bot && game.scoreTxt != null && (ClientPrefs.data.showNoteCount || ClientPrefs.data.showNPS)) {
			var line:String = statLine('', chartNotesPassed, store.totals[NoteStore.PLAYER], chartNPS, chartMaxNPS, ' | ');
			if(game.scoreTxt.text != line) game.scoreTxt.text = line;
		}

		if(statsTxt != null) {
			var s:String = 'Rendered Notes: ' + num(layer.drawnNotes) + ' (Max ' + num(layer.maxDrawn) + ')'
				+ '\nSkipped: ' + num(layer.skippedNotes)
				+ '\nIn Memory: ' + num(store.chartNotesLoaded)
				+ '\nCache Load: ' + Math.round(store.cacheLoadSeconds * 1000) + ' ms';
			if(store.streaming)
				s += '\nStream: ' + (store.streamError != null ? 'stopped: ' + store.streamError : store.streamFinished ? 'all ahead ready' : 'ready until ' + Math.round(store.streamMadeUntil / 1000) + 's');
			if(statsTxt.text != s) {
				statsTxt.text = s;
				statsTxt.y = ClientPrefs.data.downScroll ? 60 : FlxG.height - statsTxt.height - 50;
			}
		}
	}

	// old engine names so old lua scripts dont cry
	var luaNotes:Dynamic = {first: 0, written: 0, length: 0, capacity: 0};
	var luaStream:Dynamic = {madeUntil: 0, finished: false};

	function luaVars():Void
	{
		var vars = game.variables;
		luaNotes.written = luaNotes.length = store.chartNotesLoaded;
		luaNotes.capacity = store.chartNoteCount;
		luaStream.madeUntil = store.streamMadeUntil;
		luaStream.finished = store.streamFinished;
		vars.set('amountOfRenderedNotes', layer.drawnNotes);
		vars.set('skippedCount', layer.skippedNotes);
		vars.set('maxRenderedNotes', layer.maxDrawn);
		vars.set('maxSkipped', layer.maxSkipped);
		vars.set('mergedCount', layer.mergedNotes);
		vars.set('maxMerged', layer.maxMerged);
	}

	public function setupVars():Void
	{
		var vars = game.variables;
		vars.set('chartNotes', luaNotes);
		vars.set('chartStream', luaStream);
		vars.set('ffmpegMode', false);
		luaVars();
		game.setOnScripts('chartTotalNotes', store.totals[NoteStore.PLAYER]);
		game.setOnScripts('oppChartTotalNotes', store.totals[NoteStore.OPP]);
		game.setOnScripts('chartNoteCount', store.chartNoteCount);
		game.setOnScripts('chartStreaming', store.streaming);
		game.setOnScripts('keyCount', store.keys);
	}

	static function statLine(who:String, passed:Float, total:Float, nps:Float, max:Float, sep:String):String
	{
		var s:String = ClientPrefs.data.showNoteCount ? who + 'Notes: ' + num(passed) + ' / ' + num(total) : '';
		if(ClientPrefs.data.showNPS) s += (s != '' ? sep : '') + who + 'NPS: ' + num(nps) + ' (Max ' + num(max) + ')';
		return s;
	}

	function sideTxt(x:Float, align:FlxTextAlign):FlxText
	{
		var t:FlxText = new FlxText(x, 0, 600, '', 20);
		t.setFormat(Paths.font('jetbrains.ttf'), 20, FlxColor.WHITE, align, OUTLINE, FlxColor.BLACK);
		t.borderSize = 1.25;
		t.cameras = [game.camHUD];
		game.add(t);
		return t;
	}

	static function num(v:Float):String
	{
		var s:String = Std.string(Math.ffloor(v));
		var out:String = '';
		var n:Int = 0;
		var i:Int = s.length;
		while (i > 0) {
			i--;
			out = s.charAt(i) + out;
			if(++n % 3 == 0 && i > 0 && s.charAt(i - 1) != '-') out = ',' + out;
		}
		return out;
	}

	public function destroy():Void
	{
		if (layer != null) {
			if(game.noteGroup != null) game.noteGroup.remove(layer, true);
			layer.destroy();
			layer = null;
		}
		if(store != null) store.dispose();
		store = null;
	}
}
