package states.editors.content;

import objects.Note;
import shaders.RGBPalette;
import flixel.FlxBasic;
import flixel.math.FlxRect;
import flixel.animation.FlxAnimationController;
import flixel.util.FlxDestroyUtil;
import openfl.geom.ColorTransform;

// just chart data, the sprite only exists while it's on screen
class MetaNote extends FlxBasic
{
	public static var noteTypeTexts:Map<Int, FlxText> = [];
	public static var live:Array<MetaNote> = [];
	public static var frame:Int = 0;
	public static var offThread:Bool = false;

	// selection blink, only counts if tintAt is this frame
	public var tint:Float = 1;
	public var tintAt:Int = -1;

	public var isEvent:Bool = false;
	public var songData:Array<Dynamic>;
	public var sustainSprite:FlxSprite;
	public var chartY:Float = 0;
	public var chartNoteData:Int = 0;
	public var shown:Int = -1;

	public var strumTime:Float = 0;
	public var noteData:Int = 0;
	public var mustPress:Bool = false;
	public var sustainLength:Float = 0;
	public var gfNote:Bool = false;
	public var noteType(default, set):String = null;

	public var x:Float = 0;
	public var y:Float = 0;
	public var alpha:Float = 1;
	public var width(get, never):Float;
	public var height(get, never):Float;

	public var spr:FlxSprite;
	public var loaded(get, never):Bool;
	public var colorTransform(get, never):ColorTransform;
	public var animation(get, never):FlxAnimationController;
	public var rgbShader(get, never):RGBShaderReference;
	public var texture(get, never):String;

	public function new(time:Float, data:Int, songData:Array<Dynamic>)
	{
		super();
		this.songData = songData;
		this.strumTime = time;
		this.noteData = data;
		this.chartNoteData = data;
		active = false;
	}

	inline function get_width():Float return ChartingState.GRID_SIZE;
	inline function get_height():Float return ChartingState.GRID_SIZE;
	inline function get_loaded():Bool return spr != null;
	function get_colorTransform() return sprite().colorTransform;
	function get_animation() return sprite().animation;
	function get_rgbShader()
	{
		var n:Note = Std.downcast(sprite(), Note);
		return n != null ? n.rgbShader : null;
	}
	function get_texture()
	{
		var n:Note = spr != null ? Std.downcast(spr, Note) : null;
		return n != null ? n.texture : '';
	}

	function set_noteType(v:String):String
	{
		noteType = v;
		if(spr != null) drop();
		return v;
	}

	function makeSprite():FlxSprite
	{
		var n:Note = new Note(strumTime, noteData, null, false, true);
		n.useExtraKeys(ChartingState.GRID_COLUMNS_PER_PLAYER);
		n.mustPress = mustPress;
		n.gfNote = gfNote;
		n.noteType = noteType;
		n.sustainLength = sustainLength;
		fit(n);
		return n;
	}

	public static function fit(s:FlxSprite)
	{
		s.updateHitbox();
		if(s.width > s.height)
			s.setGraphicSize(ChartingState.GRID_SIZE);
		else
			s.setGraphicSize(0, ChartingState.GRID_SIZE);
		s.updateHitbox();
	}

	public function sprite():FlxSprite
	{
		if(spr == null)
		{
			spr = makeSprite();
			spr.scrollFactor.x = 0;
			spr.active = false;
			live.push(this);
		}
		spr.x = x + (ChartingState.GRID_SIZE - spr.width) / 2;
		spr.y = y + (ChartingState.GRID_SIZE - spr.height) / 2;
		spr.alpha = alpha;
		spr.cameras = cameras;
		return spr;
	}

	public function drop()
	{
		spr = FlxDestroyUtil.destroy(spr);
		sustainSprite = FlxDestroyUtil.destroy(sustainSprite);
	}

	// no sprite needed, x doesnt scroll
	public function getScreenBounds(?r:FlxRect, ?cam:FlxCamera):FlxRect
	{
		if(r == null) r = FlxRect.get();
		if(cam == null) cam = FlxG.camera;
		return r.set(x, y - cam.scroll.y, ChartingState.GRID_SIZE, ChartingState.GRID_SIZE);
	}

	public function setGraphicSize(w:Float = 0, h:Float = 0)
		if(spr != null) spr.setGraphicSize(w, h);

	public function updateHitbox()
		if(spr != null) spr.updateHitbox();

	public function reloadNote(tex:String = '', post:String = '')
	{
		var n:Note = spr != null ? Std.downcast(spr, Note) : null;
		if(n == null) return;
		n.reloadNote(tex, post);
		fit(n);
	}

	public function changeNoteData(v:Int)
	{
		this.chartNoteData = v; //despite being so arbitrary its sadly needed to fix a bug on moving notes
		this.songData[1] = v;
		this.noteData = v % ChartingState.GRID_COLUMNS_PER_PLAYER;
		this.mustPress = (v < ChartingState.GRID_COLUMNS_PER_PLAYER);
		if(spr != null) drop();
	}

	public function setStrumTime(v:Float)
	{
		this.songData[0] = v;
		this.strumTime = v;
		var n:Note = spr != null ? Std.downcast(spr, Note) : null;
		if(n != null) n.strumTime = v;
	}

	var _lastZoom:Float = -1;
	var _susH:Float = 0;
	var _susDirty:Bool = false;
	public function setSustainLength(v:Float, stepCrochet:Float, zoom:Float = 1)
	{
		_lastZoom = zoom;
		v = Math.round(v / (stepCrochet / 2)) * (stepCrochet / 2);
		songData[2] = sustainLength = Math.max(Math.min(v, stepCrochet * 128), 0);

		if(sustainLength > 0)
		{
			_susH = Math.max(ChartingState.GRID_SIZE/4, (Math.round((v * ChartingState.GRID_SIZE + ChartingState.GRID_SIZE) / stepCrochet) * zoom) - ChartingState.GRID_SIZE/2);
			_susDirty = true;
		}
	}

	public var susH(get, never):Float;
	inline function get_susH() return _susH;

	public var hasSustain(get, never):Bool;
	function get_hasSustain() return (!isEvent && sustainLength > 0);

	public function updateSustainToZoom(stepCrochet:Float, zoom:Float = 1)
	{
		if(_lastZoom == zoom) return;
		setSustainLength(sustainLength, stepCrochet, zoom);
	}

	public function updateSustainToStepCrochet(stepCrochet:Float)
	{
		if(_lastZoom < 0) return;
		setSustainLength(sustainLength, stepCrochet, _lastZoom);
	}

	// make the labels on the main thread, loading thread just looks them up
	public static function prepTypeTexts(count:Int)
	{
		var tmp:MetaNote = new MetaNote(0, 0, null);
		for (i in -1...count) if(i != 0) tmp.findNoteTypeText(i);
		tmp.destroy();
	}

	public var typeText(get, never):FlxText;
	inline function get_typeText() return _noteTypeText;

	var _noteTypeText:FlxText;
	public function findNoteTypeText(num:Int)
	{
		var txt:FlxText = null;
		if(num != 0)
		{
			if(!noteTypeTexts.exists(num) && !offThread)
			{
				txt = new FlxText(0, 0, ChartingState.GRID_SIZE, (num > 0) ? Std.string(num) : '?', 16);
				txt.autoSize = false;
				txt.alignment = CENTER;
				txt.borderStyle = SHADOW;
				txt.shadowOffset.set(2, 2);
				txt.borderColor = FlxColor.BLACK;
				txt.scrollFactor.x = 0;
				noteTypeTexts.set(num, txt);
			}
			else txt = noteTypeTexts.get(num);
		}
		return (_noteTypeText = txt);
	}

	// stacked notes land on the same pixel, only draw one
	static var _frame:Float = -1.0;
	static var _laneY:Array<Float> = [];

	function offscreen():Bool
	{
		var cam:FlxCamera = camera;
		if(cam == null) return false;
		var sy:Float = y - cam.scroll.y;
		var bottom:Float = sy + ChartingState.GRID_SIZE + (hasSustain ? _susH : 0);
		return bottom < -ChartingState.GRID_SIZE || sy > cam.height + ChartingState.GRID_SIZE;
	}

	function stacked():Bool
	{
		if(isEvent || hasSustain) return false;
		if(_frame != FlxG.game.ticks)
		{
			_frame = FlxG.game.ticks;
			_laneY.resize(0);
		}
		var lane:Int = Std.int(songData[1]);
		while(_laneY.length <= lane) _laneY.push(Math.NEGATIVE_INFINITY);
		if(Math.abs(_laneY[lane] - y) < 0.5) return true;
		_laneY[lane] = y;
		return false;
	}

	override function draw()
	{
		if(offscreen() || stacked()) return;
		var s:FlxSprite = sprite();

		if(hasSustain)
		{
			if(sustainSprite == null)
			{
				sustainSprite = new FlxSprite().makeGraphic(1, 1, FlxColor.WHITE);
				sustainSprite.scrollFactor.x = 0;
				_susDirty = true;
			}
			if(_susDirty)
			{
				sustainSprite.setGraphicSize(8, _susH);
				sustainSprite.updateHitbox();
				_susDirty = false;
			}
			sustainSprite.x = s.x + s.width/2 - sustainSprite.width/2;
			sustainSprite.y = s.y + s.height/2;
			sustainSprite.alpha = alpha;
			sustainSprite.cameras = cameras;
			sustainSprite.draw();
		}
		s.draw();

		if(_noteTypeText != null && _noteTypeText.exists && _noteTypeText.visible)
		{
			_noteTypeText.x = s.x + s.width/2 - _noteTypeText.width/2;
			_noteTypeText.y = s.y + s.height/2 - _noteTypeText.height/2;
			_noteTypeText.alpha = alpha;
			_noteTypeText.cameras = cameras;
			_noteTypeText.draw();
		}
	}

	override function destroy()
	{
		drop();
		super.destroy();
	}
}

class EventMetaNote extends MetaNote
{
	public var eventText:FlxText;
	public function new(time:Float, eventData:Dynamic)
	{
		super(time, -1, eventData);
		this.isEvent = true;
		events = eventData[1];

		eventText = new FlxText(0, 0, 400, '', 12);
		eventText.setFormat(Paths.font('jetbrains.ttf'), 12, FlxColor.WHITE, RIGHT);
		eventText.scrollFactor.x = 0;
		updateEventText();
	}

	override function makeSprite():FlxSprite
	{
		var s:FlxSprite = new FlxSprite().loadGraphic(Paths.image('editors/eventIcon'));
		s.setGraphicSize(ChartingState.GRID_SIZE);
		s.updateHitbox();
		return s;
	}

	override function draw()
	{
		if(offscreen()) return;
		if(eventText != null && eventText.exists && eventText.visible)
		{
			eventText.y = this.y + this.height/2 - eventText.height/2;
			eventText.alpha = this.alpha;
			eventText.cameras = cameras;
			eventText.draw();
		}
		super.draw();
	}

	override function setSustainLength(v:Float, stepCrochet:Float, zoom:Float = 1) {}

	public var events:Array<Array<String>>;
	public function updateEventText()
	{
		var myTime:Float = Math.floor(this.strumTime);
		if(events.length == 1)
		{
			var event = events[0];
			eventText.text = 'Event: ${event[0]} ($myTime ms)\nValue 1: ${event[1]}\nValue 2: ${event[2]}';
		}
		else if(events.length > 1)
		{
			var eventNames:Array<String> = [for (event in events) event[0]];
			eventText.text = '${events.length} Events ($myTime ms):\n${eventNames.join(', ')}';
		}
		else eventText.text = 'ERROR FAILSAFE';
	}

	override function destroy()
	{
		eventText = FlxDestroyUtil.destroy(eventText);
		super.destroy();
	}
}
