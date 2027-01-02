package states.editors.content;

import flixel.FlxObject;
import flixel.group.FlxGroup;
import flixel.util.FlxStringUtil;
import openfl.display.BitmapData;
import openfl.geom.Rectangle;

class ChartNpsGraph extends FlxGroup
{
	inline static var SLOT_MS = 50;
	inline static var WINDOW:Int = Std.int(1000 / SLOT_MS);
	static inline var BUDGET:Float = 0.004;

	static inline var PLAYER_COLOR:FlxColor = 0xFF4FA3FF;
	static inline var OPP_COLOR:FlxColor = 0xFFE0535C;

	public var getNotes:Void->Array<MetaNote>;
	// everything thats not a real note right now, already counted per slot
	public var getPack:Void->NotePack;
	public var getLength:Void->Float;
	public var onSeek:Float->Void;

	var bg:FlxSprite;
	var info:FlxText;
	var plot:FlxSprite;
	var marker:FlxSprite;
	var hoverLine:FlxSprite;
	var endLabel:FlxText;
	var scaleLabel:FlxText;

	var plotW:Int;
	var plotH:Int;

	var player:Array<Int> = [];
	var opp:Array<Int> = [];
	var lastTime:Float = 0;
	var total:Float = 0;

	// counted over a few frames so huge charts dont hitch
	var scanning:Bool = false;
	var scanAt:Int = 0;
	var scanList:Array<MetaNote>;
	var scanP:Array<Int>;
	var scanO:Array<Int>;
	var scanLast:Float = 0;

	var dirty:Bool = true;
	var hasData:Bool = false;
	var lastCount:Float = -1;
	var lastStamp:Int = -1;
	var lastPack:NotePack = null;
	var drawnLength:Float = -1;

	var colP:Array<Float> = [];
	var colO:Array<Float> = [];
	var colTime:Array<Float> = [];
	var peak:Float = 0;
	var peakTime:Float = 0;
	var graphLength:Float = 0;

	var dragging:Bool = false;
	var lastInfo:String = null;

	// the window this lives in, we just tag along
	public var box:PsychUIBox;
	var posX:Float;
	var posY:Float;

	public function new(x:Float, y:Float, width:Int, height:Int)
	{
		super();
		posX = x;
		posY = y;
		plotW = width - 12;
		plotH = height - 40;

		// the box draws the bg now, this one just eats the mouse
		bg = new FlxSprite(x, y).makeGraphic(width, height, FlxColor.BLACK);
		bg.alpha = 0;
		add(bg);

		info = new FlxText(x + 6, y + 4, width - 12, '', 8);
		add(info);

		plot = new FlxSprite(x + 6, y + 18);
		plot.makeGraphic(plotW, plotH, 0x00000000, true);
		add(plot);

		hoverLine = new FlxSprite(0, plot.y).makeGraphic(1, plotH, FlxColor.WHITE);
		hoverLine.alpha = 0.35;
		hoverLine.visible = false;
		add(hoverLine);

		marker = new FlxSprite(0, plot.y - 2).makeGraphic(2, plotH + 4, 0xFFFFE066);
		add(marker);

		scaleLabel = new FlxText(plot.x + 2, plot.y + 1, 0, '', 8);
		scaleLabel.alpha = 0.7;
		add(scaleLabel);

		var startLabel:FlxText = new FlxText(plot.x, plot.y + plotH + 2, 0, '0:00', 8);
		startLabel.alpha = 0.7;
		add(startLabel);
		endLabel = new FlxText(plot.x, plot.y + plotH + 2, plotW, '', 8);
		endLabel.alignment = RIGHT;
		endLabel.alpha = 0.7;
		add(endLabel);

		forEachOfType(FlxSprite, spr -> spr.scrollFactor.set());
	}

	public function markDirty():Void
		dirty = true;

	public function moveTo(x:Float, y:Float):Void
	{
		var dx:Float = x - posX;
		var dy:Float = y - posY;
		if(dx == 0 && dy == 0) return;
		posX = x;
		posY = y;
		forEachOfType(FlxObject, obj -> {
			obj.x += dx;
			obj.y += dy;
		});
	}

	public function mouseOver():Bool
		return visible && FlxG.mouse.overlaps(bg, bg.camera);

	override function update(elapsed:Float)
	{
		if(box != null)
		{
			visible = box.visible && !box.isMinimized;
			moveTo(box.x, box.y + box.tabHeight);
		}
		if(getNotes == null) return;
		var list:Array<MetaNote> = getNotes();
		var pk:NotePack = getPack != null ? getPack() : null;
		var all:Float = list.length + (pk != null ? pk.count : 0);
		if(all != lastCount || pk != lastPack || (pk != null && pk.stamp != lastStamp)) dirty = true;
		lastCount = all;
		lastPack = pk;
		if(pk != null) lastStamp = pk.stamp;

		if(!visible)
		{
			dragging = false;
			return;
		}

		if(dirty && !scanning) startScan(list);
		if(scanning) continueScan();

		if(hasData && Math.max(musicLength(), lastTime) != drawnLength) redraw();

		updateMouse();
		updateMarker();
		updateInfo();
		super.update(elapsed);
	}

	inline function musicLength():Float
		return getLength != null ? getLength() : 0;

	function startScan(list:Array<MetaNote>)
	{
		dirty = false;
		scanning = true;
		scanAt = 0;
		scanList = list.copy();
		var pk:NotePack = getPack != null ? getPack() : null;
		scanP = pk != null ? pk.slotP.copy() : [];
		scanO = pk != null ? pk.slotO.copy() : [];
		scanLast = Math.max(0, Math.max(scanP.length, scanO.length) - 1) * SLOT_MS;
	}

	function continueScan()
	{
		var stop:Float = haxe.Timer.stamp() + BUDGET;
		var n:Int = 0;
		while(scanAt < scanList.length)
		{
			var note:MetaNote = scanList[scanAt++];
			if(note == null || note.isEvent) continue;
			var t:Float = note.strumTime;
			if(t < 0) continue;
			var slot:Int = Std.int(t / SLOT_MS);
			var arr:Array<Int> = note.mustPress ? scanP : scanO;
			while(arr.length <= slot) arr.push(0);
			arr[slot]++;
			if(t > scanLast) scanLast = t;
			if(++n % 2048 == 0 && haxe.Timer.stamp() > stop) return;
		}

		player = scanP;
		opp = scanO;
		lastTime = scanLast;
		total = 0;
		for(c in player) total += c;
		for (c in opp) total += c;
		scanning = false;
		scanList = null;
		hasData = true;
		redraw();
	}

	function redraw():Void
	{
		drawnLength = Math.max(musicLength(), lastTime);
		graphLength = Math.max(drawnLength, 1000);

		var slots:Int = Std.int(Math.max(player.length, opp.length));
		var sumP:Array<Float> = [0];
		var sumO:Array<Float> = [0];
		for (i in 0...slots)
		{
			sumP.push(sumP[i] + (i < player.length ? player[i] : 0));
			sumO.push(sumO[i] + (i < opp.length ? opp[i] : 0));
		}
		inline function win(sums:Array<Float>, s:Int):Float
		{
			var a:Int = Std.int(Math.max(0, Math.min(slots, s)));
			var b:Int = Std.int(Math.max(0, Math.min(slots, s + WINDOW)));
			return sums[b] - sums[a];
		}

		peak = 0;
		peakTime = 0;
		for (s in 0...slots)
		{
			var n:Float = win(sumP, s) + win(sumO, s);
			if(n > peak)
			{
				peak = n;
				peakTime = s * SLOT_MS;
			}
		}

		colP.resize(0);
		colO.resize(0);
		colTime.resize(0);
		var colMax:Float = 0;
		var msPerCol:Float = graphLength / plotW;
		for(c in 0...plotW)
		{
			var t0:Float = c * msPerCol;
			var first:Int = Std.int(t0 / SLOT_MS - WINDOW / 2);
			var last:Int = Std.int(Math.max(first, (t0 + msPerCol) / SLOT_MS - WINDOW / 2 - 1));
			var bestP:Float = 0, bestO:Float = 0, best:Float = -1;
			var s:Int = first;
			while(s <= last)
			{
				var p:Float = win(sumP, s);
				var o:Float = win(sumO, s);
				if(p + o > best)
				{
					best = p + o;
					bestP = p;
					bestO = o;
				}
				s++;
			}
			colP.push(bestP);
			colO.push(bestO);
			colTime.push(t0 + msPerCol / 2);
			if(bestP + bestO > colMax) colMax = bestP + bestO;
		}

		var top:Float = niceTop(colMax);
		var pixels:BitmapData = plot.pixels;
		var rect:Rectangle = new Rectangle(0, 0, plotW, plotH);
		pixels.fillRect(rect, 0x40000000);
		for(i in 1...4)
		{
			rect.setTo(0, Math.round(plotH * i / 4), plotW, 1);
			pixels.fillRect(rect, 0x30FFFFFF);
		}
		for(c in 0...plotW)
		{
			var pH:Int = Math.round(colP[c] / top * plotH);
			var oH:Int = Math.round((colP[c] + colO[c]) / top * plotH) - pH;
			if(pH > 0)
			{
				rect.setTo(c, plotH - pH, 1, pH);
				pixels.fillRect(rect, PLAYER_COLOR);
			}
			if(oH > 0)
			{
				rect.setTo(c, plotH - pH - oH, 1, oH);
				pixels.fillRect(rect, OPP_COLOR);
			}
		}
		plot.dirty = true;

		scaleLabel.text = colMax > 0 ? num(top) + ' NPS' : '';
		endLabel.text = time(graphLength);
		lastInfo = null;
	}

	static function niceTop(v:Float):Float
	{
		if(v <= 0) return 1;
		var mag:Float = Math.pow(10, Math.floor(Math.log(v) / Math.log(10)));
		for(m in [1.0, 2.0, 5.0, 10.0])
			if(v <= m * mag) return m * mag;
		return v;
	}

	function mouseColumn():Int
	{
		var mx:Float = FlxG.mouse.viewX - plot.x;
		if(mx < 0 || mx >= plotW || FlxG.mouse.viewY < plot.y - 4 || FlxG.mouse.viewY > plot.y + plotH + 14) return -1;
		return Std.int(mx);
	}

	function updateMouse():Void
	{
		var col:Int = hasData ? mouseColumn() : -1;
		if(col >= 0 && FlxG.mouse.justPressed) dragging = true;
		if(!FlxG.mouse.pressed) dragging = false;

		hoverLine.visible = col >= 0;
		if(col >= 0) hoverLine.x = plot.x + col;

		if(dragging && onSeek != null)
		{
			var x:Float = FlxMath.bound(FlxG.mouse.viewX - plot.x, 0, plotW - 1);
			onSeek(x / plotW * graphLength);
		}
	}

	function updateMarker():Void
	{
		marker.visible = hasData && graphLength > 0;
		if(marker.visible) marker.x = plot.x + FlxMath.bound(Conductor.songPosition / graphLength, 0, 1) * (plotW - 1) - 0.5;
	}

	function updateInfo():Void
	{
		var text:String;
		var col:Int = hasData ? mouseColumn() : -1;
		if(!hasData) text = 'Counting notes...';
		else if(col >= 0 && col < colTime.length)
			text = time(colTime[col]) + '  ' + num(colP[col] + colO[col]) + ' NPS  (BF ' + num(colP[col]) + ' / Opp ' + num(colO[col]) + ')';
		else if(total == 0) text = 'No notes yet';
		else text = 'Peak ' + num(peak) + ' NPS at ' + time(peakTime) + '  |  ' + num(total) + ' notes';
		if(scanning && hasData) text += '  (updating)';
		if(text != lastInfo)
		{
			lastInfo = text;
			info.text = text;
		}
	}

	static inline function num(n:Float):String
		return FlxStringUtil.formatMoney(n, false);

	static inline function time(ms:Float):String
		return FlxStringUtil.formatTime(ms / 1000);
}
