package aqua;

import flash.display.Bitmap;
import flash.display.BitmapData;
import flash.display.Sprite;
import flash.geom.Matrix;
import flash.geom.Point;
import flash.geom.Rectangle;
import flixel.system.FlxBasePreloader;
import haxe.Resource;
import openfl.Lib;
import openfl.utils.ByteArray;

typedef SparrowFrame =
{
	var x:Int;
	var y:Int;
	var width:Int;
	var height:Int;
	var frameX:Int;
	var frameY:Int;
	var frameWidth:Int;
	var frameHeight:Int;
	var rotated:Bool;
}

class Preload extends FlxBasePreloader
{
	static inline var FPS:Float = 24.0;
	static inline var SPRITE_SCALE:Float = 0.30;
	static inline var OFFSET_X:Float = 40.0;
	static inline var OFFSET_Y:Float = 0.0;

	static inline var SCREEN_PADDING:Float = 30.0;
	static inline var BAR_BF_GAP:Float = 20.0;
	static inline var BAR_HEIGHT:Int = 18;
	static inline var TEXT_SCALE:Float = 0.75;
	static inline var LETTER_SPACING:Int = 3;

	static inline var DISPLAY_DURATION:Float = 2.0;
	static inline var FADE_DURATION:Float = 0.2;

	var sheet:BitmapData;
	var frames:Array<SparrowFrame> = [];
	var currentFrameData:BitmapData;
	var animDisplay:Bitmap;

	var fontSheet:BitmapData;
	var fontMap:Map<String, Array<SparrowFrame>> = new Map();
	var textBitmapData:BitmapData;
	var textDisplay:Bitmap;
	var textString:String = "Loading...";

	var barBackground:Sprite;
	var barFill:Sprite;
	var frameTimer:Float = 0;
	var currentFrame:Int = 0;
	var lastTime:Float = 0.0;

	var fadeOverlay:Sprite;
	var elapsedTotal:Float = 0;
	var assetsReady:Bool = false;
	var finishedClosing:Bool = false;

	public function new(MinDisplayTime:Float = 2.0, ?AllowedURLs:Array<String>)
	{
		super(MinDisplayTime, AllowedURLs);
	}

	override function create():Void
	{
		this._width = Lib.current.stage.stageWidth;
		this._height = Lib.current.stage.stageHeight;

		var xmlText = Resource.getString("bf_xml");
		if (xmlText != null)
			frames = parseSparrowXML(xmlText, "run");

		var pngBytes = Resource.getBytes("bf_png");
		if (pngBytes != null)
			sheet = BitmapData.fromBytes(ByteArray.fromBytes(pngBytes));

		var canvasW:Int = frames.length > 0 ? frames[0].frameWidth : 700;
		var canvasH:Int = frames.length > 0 ? frames[0].frameHeight : 612;
		currentFrameData = new BitmapData(canvasW, canvasH, true, 0x00000000);

		animDisplay = new Bitmap(currentFrameData);
		animDisplay.smoothing = true;
		animDisplay.scaleX = animDisplay.scaleY = SPRITE_SCALE;

		var scaledW:Float = canvasW * SPRITE_SCALE;
		var scaledH:Float = canvasH * SPRITE_SCALE;

		animDisplay.x = (_width - scaledW - SCREEN_PADDING) + OFFSET_X;
		animDisplay.y = (_height - scaledH - SCREEN_PADDING) + OFFSET_Y;
		addChild(animDisplay);

		if (frames.length > 0 && sheet != null)
			updateFrameGraphic(0);

		var barX:Float = SCREEN_PADDING;
		var barY:Float = _height - BAR_HEIGHT - SCREEN_PADDING;
		var barWidth:Float = Math.max(100, animDisplay.x - barX - BAR_BF_GAP);

		barBackground = new Sprite();
		barBackground.graphics.beginFill(0x222222);
		barBackground.graphics.lineStyle(2, 0x2B2B2B);
		barBackground.graphics.drawRect(0, 0, barWidth, BAR_HEIGHT);
		barBackground.graphics.endFill();
		barBackground.x = barX;
		barBackground.y = barY;
		addChild(barBackground);

		barFill = new Sprite();
		barFill.graphics.beginFill(0xFFFFFF);
		barFill.graphics.drawRect(0, 0, barWidth - 4, BAR_HEIGHT - 4);
		barFill.graphics.endFill();
		barFill.x = barX + 2;
		barFill.y = barY + 2;
		barFill.scaleX = 0;
		addChild(barFill);

		var fontXmlText = Resource.getString("default_xml");
		if (fontXmlText != null)
			parseFontXML(fontXmlText);

		var fontPngBytes = Resource.getBytes("default_png");
		if (fontPngBytes != null)
			fontSheet = BitmapData.fromBytes(ByteArray.fromBytes(fontPngBytes));

		if (fontSheet != null)
		{
			textBitmapData = new BitmapData(600, 80, true, 0x00000000);
			textDisplay = new Bitmap(textBitmapData);
			textDisplay.smoothing = true;
			textDisplay.scaleX = textDisplay.scaleY = TEXT_SCALE;
			textDisplay.x = barX;
			textDisplay.y = barY - (80 * TEXT_SCALE) - 8;
			addChild(textDisplay);

			updateTextGraphic(0);
		}

		fadeOverlay = new Sprite();
		fadeOverlay.graphics.beginFill(0x000000);
		fadeOverlay.graphics.drawRect(0, 0, _width, _height);
		fadeOverlay.graphics.endFill();
		fadeOverlay.alpha = 0;
		addChild(fadeOverlay);

		lastTime = Lib.getTimer();
		super.create();
	}

	override function onLoaded():Void
	{
		assetsReady = true;
	}

	override function update(Percent:Float):Void
	{
		var now:Float = Lib.getTimer();
		var dt:Float = (now - lastTime) / 1000.0;
		lastTime = now;

		if (dt > 0.1)
			dt = 0.016;

		frameTimer += dt;
		if (frameTimer >= 1.0 / FPS)
		{
			frameTimer -= 1.0 / FPS;
			currentFrame++;

			if (frames.length > 0 && sheet != null)
				updateFrameGraphic(currentFrame % frames.length);

			if (fontSheet != null)
				updateTextGraphic(currentFrame);
		}

		elapsedTotal += dt;

		var visualProgress:Float = Math.min(1.0, elapsedTotal / DISPLAY_DURATION);
		if (!assetsReady)
			visualProgress = Math.min(visualProgress, Percent);

		if (barFill != null)
			barFill.scaleX = visualProgress;

		if (assetsReady && elapsedTotal >= DISPLAY_DURATION)
		{
			var fadeElapsed:Float = elapsedTotal - DISPLAY_DURATION;
			if (fadeOverlay != null)
				fadeOverlay.alpha = Math.min(1.0, fadeElapsed / FADE_DURATION);

			if (fadeElapsed >= FADE_DURATION && !finishedClosing)
			{
				finishedClosing = true;
				super.onLoaded();
				return;
			}
		}

		super.update(finishedClosing ? 1.0 : Math.min(0.99, visualProgress));
	}

	function cleanXML(leRawerinos:String):String
	{
		if (leRawerinos.charCodeAt(0) == 0xFEFF)
			leRawerinos = leRawerinos.substr(1);
		var indexShit = leRawerinos.indexOf("<");
		return indexShit > 0 ? leRawerinos.substr(indexShit) : leRawerinos;
	}

	function parseSparrowXML(pissAndShittium:String, animPrefix:String):Array<SparrowFrame>
	{
		var result:Array<SparrowFrame> = [];
		var xml = Xml.parse(cleanXML(pissAndShittium)).firstElement();
		for (node in xml.elementsNamed("SubTexture"))
		{
			var name = node.get("name");
			if (name != null && StringTools.startsWith(name, animPrefix))
			{
				result.push({
					x: Std.parseInt(node.get("x")),
					y: Std.parseInt(node.get("y")),
					width: Std.parseInt(node.get("width")),
					height: Std.parseInt(node.get("height")),
					frameX: node.exists("frameX") ? Std.parseInt(node.get("frameX")) : 0,
					frameY: node.exists("frameY") ? Std.parseInt(node.get("frameY")) : 0,
					frameWidth: node.exists("frameWidth") ? Std.parseInt(node.get("frameWidth")) : Std.parseInt(node.get("width")),
					frameHeight: node.exists("frameHeight") ? Std.parseInt(node.get("frameHeight")) : Std.parseInt(node.get("height")),
					rotated: node.get("rotated") == "true"
				});
			}
		}
		return result;
	}

	function parseFontXML(pissAndShittium:String):Void
	{
		var xml = Xml.parse(cleanXML(pissAndShittium)).firstElement();
		for (node in xml.elementsNamed("SubTexture"))
		{
			var name = node.get("name");
			if (name == null || name.length < 5)
				continue;

			var glyphKey = name.substr(0, name.length - 4);
			if (!fontMap.exists(glyphKey))
				fontMap.set(glyphKey, []);

			fontMap.get(glyphKey).push({
				x: Std.parseInt(node.get("x")),
				y: Std.parseInt(node.get("y")),
				width: Std.parseInt(node.get("width")),
				height: Std.parseInt(node.get("height")),
				frameX: node.exists("frameX") ? Std.parseInt(node.get("frameX")) : 0,
				frameY: node.exists("frameY") ? Std.parseInt(node.get("frameY")) : 0,
				frameWidth: node.exists("frameWidth") ? Std.parseInt(node.get("frameWidth")) : Std.parseInt(node.get("width")),
				frameHeight: node.exists("frameHeight") ? Std.parseInt(node.get("frameHeight")) : Std.parseInt(node.get("height")),
				rotated: node.get("rotated") == "true"
			});
		}
	}

	function updateFrameGraphic(index:Int):Void
	{
		var f = frames[index];
		currentFrameData.fillRect(currentFrameData.rect, 0x00000000);

		var destX:Float = -f.frameX;
		var destY:Float = -f.frameY;

		if (!f.rotated)
		{
			currentFrameData.copyPixels(sheet, new Rectangle(f.x, f.y, f.width, f.height), new Point(destX, destY));
		}
		else
		{
			var temp = new BitmapData(f.width, f.height, true, 0x00000000);
			temp.copyPixels(sheet, new Rectangle(f.x, f.y, f.width, f.height), new Point(0, 0));

			var matrix = new Matrix();
			matrix.rotate(-Math.PI / 2);
			matrix.translate(destX, destY + f.width);

			currentFrameData.draw(temp, matrix);
			temp.dispose();
		}
	}

	function updateTextGraphic(frameTick:Int):Void
	{
		textBitmapData.fillRect(textBitmapData.rect, 0x00000000);

		var cursorX:Float = 0;
		var baselineY:Float = 65;

		for (i in 0...textString.length)
		{
			var ch = textString.charAt(i);
			if (ch == " ")
			{
				cursorX += 20;
				continue;
			}

			var key = switch (ch)
			{
				case ".": "-period-";
				case "!": "-exclamation point-";
				case "?": "-question mark-";
				case ",": "-comma-";
				case "-": "-dash-";
				case "'": "-apostraphie-";
				default: ch;
			};

			var glyphFrames = fontMap.get(key);
			if (glyphFrames != null && glyphFrames.length > 0)
			{
				var f = glyphFrames[frameTick % glyphFrames.length];
				var yOffset:Float = (ch == "g" || ch == "y" || ch == "p" || ch == "q" || ch == "j") ? 10 : 0;
				var drawY:Float = baselineY - f.height + yOffset;

				textBitmapData.copyPixels(fontSheet, new Rectangle(f.x, f.y, f.width, f.height), new Point(cursorX, drawY));
				cursorX += f.width + LETTER_SPACING;
			}
		}
	}

	override function destroy():Void
	{
		if (sheet != null)
			sheet.dispose();
		if (currentFrameData != null)
			currentFrameData.dispose();
		if (fontSheet != null)
			fontSheet.dispose();
		if (textBitmapData != null)
			textBitmapData.dispose();
		super.destroy();
	}
}
