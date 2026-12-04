package states.editors.content;

import flixel.FlxObject;
import flixel.group.FlxGroup;
import objects.Character;
import states.editors.content.MetaNote;

class ChartLilChars extends FlxGroup
{
	static final singAnims:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];

	public var getEvents:Void->Array<EventMetaNote>;

	// the window this lives in, same thing as the nps graph and information and othershit yeahea
	public var box:PsychUIBox;
	var posX:Float;
	var posY:Float;
	var w:Int;
	var h:Int;
	var slotW:Float;
	var slotH:Float;

	var bg:FlxSprite;
	var oppLabel:FlxText;
	var bfLabel:FlxText;

	var bf:Character;
	var opp:Character;
	var bfName:String;
	var oppName:String;
	var bfHold:Float = 0;
	var oppHold:Float = 0;
	var lastBeat:Int = -1;
	var wasPlaying:Bool = false;

	// loading characters is slow as shit so keep every one we made
	var made:Map<String, Character> = [];

	public function new(x:Float, y:Float, width:Int, height:Int)
	{
		super();
		posX = x;
		posY = y;
		w = width;
		h = height;
		slotW = w / 2 - 30;
		slotH = h - 40;

		bg = new FlxSprite(x, y).makeGraphic(w, h, FlxColor.BLACK);
		bg.alpha = 0;
		add(bg);

		oppLabel = new FlxText(x, y + h - 14, w / 2, '', 8);
		oppLabel.alignment = CENTER;
		oppLabel.alpha = 0.7;
		add(oppLabel);
		bfLabel = new FlxText(x + w / 2, y + h - 14, w / 2, '', 8);
		bfLabel.alignment = CENTER;
		bfLabel.alpha = 0.7;
		add(bfLabel);

		forEachOfType(FlxSprite, spr -> spr.scrollFactor.set());
	}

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
		for (c in made)
		{
			if(c == null || members.contains(c)) continue;
			c.x += dx;
			c.y += dy;
		}
	}

	override function update(elapsed:Float)
	{
		if(box != null)
		{
			visible = box.visible && !box.isMinimized;
			moveTo(box.x, box.y + box.tabHeight);
		}
		if(!visible) return;

		refresh();

		var playing:Bool = FlxG.sound.music != null && FlxG.sound.music.playing;
		if(wasPlaying && !playing) reset();
		wasPlaying = playing;

		var beat:Int = Conductor.crochet > 0 ? Math.floor(Conductor.songPosition / Conductor.crochet) : 0;
		var newBeat:Bool = playing && beat != lastBeat;
		lastBeat = beat;
		bfHold = tick(bf, bfHold, elapsed, newBeat ? beat : -1);
		oppHold = tick(opp, oppHold, elapsed, newBeat ? beat : -1);

		super.update(elapsed);
	}

	public function sing(player:Bool, dir:Int):Void
	{
		var c:Character = player ? bf : opp;
		if(!visible || c == null) return;
		var anim:String = singAnims[((dir % 4) + 4) % 4];
		if(!c.hasAnimation(anim)) return;
		c.playAnim(anim, true);
		if(player) bfHold = 0;
		else oppHold = 0;
	}

	public function reset():Void
	{
		bfHold = oppHold = 0;
		dance(bf);
		dance(opp);
	}

	// whoever the last change character event before the song position says
	function refresh():Void
	{
		var song = PlayState.SONG;
		var nb:String = song != null && song.player1 != null ? song.player1 : 'bf';
		var no:String = song != null && song.player2 != null ? song.player2 : 'dad';

		var evs:Array<EventMetaNote> = getEvents != null ? getEvents() : null;
		if(evs != null)
		{
			var pos:Float = Conductor.songPosition;
			var bfAt:Float = Math.NEGATIVE_INFINITY;
			var oppAt:Float = Math.NEGATIVE_INFINITY;
			for (ev in evs)
			{
				if(ev == null || ev.events == null || ev.strumTime > pos) continue;
				for (e in ev.events)
				{
					if(e == null || e[0] != 'Change Character' || e[2] == null) continue;
					var name:String = e[2].trim();
					if(name.length < 1) continue;
					switch(whoIs(e[1]))
					{
						case 0:
							if(ev.strumTime >= bfAt)
							{
								bfAt = ev.strumTime;
								nb = name;
							}
						case 1:
							if(ev.strumTime >= oppAt)
							{
								oppAt = ev.strumTime;
								no = name;
							}
					}
				}
			}
		}

		if(nb != bfName)
		{
			bfName = nb;
			bf = swap(bf, nb, true);
			bfHold = 0;
			bfLabel.text = bf != null ? nb : '$nb (cant show)';
		}
		if(no != oppName)
		{
			oppName = no;
			opp = swap(opp, no, false);
			oppHold = 0;
			oppLabel.text = opp != null ? no : '$no (cant show)';
		}
	}

	static function whoIs(v:String):Int
	{
		if(v == null) return 0;
		var s:String = v.toLowerCase().trim();
		switch(s)
		{
			case 'gf' | 'girlfriend': return 2;
			case 'dad' | 'opponent': return 1;
		}
		var n:Null<Int> = Std.parseInt(s);
		return n != null ? n : 0;
	}

	function swap(old:Character, name:String, isPlayer:Bool):Character
	{
		if(old != null) remove(old, true);

		var key:String = (isPlayer ? 'bf:' : 'opp:') + name;
		var c:Character = made.exists(key) ? made.get(key) : make(name, isPlayer);
		made.set(key, c);
		if(c == null) return null;

		insert(members.indexOf(oppLabel), c);
		dance(c);
		return c;
	}

	function make(name:String, isPlayer:Bool):Character
	{
		var c:Character = null;
		try
		{
			c = new Character(0, 0, name, isPlayer);
		}
		catch(e:Dynamic)
		{
			return null;
		}
		if(c.missingCharacter && c.missingText != null) c.missingText.text = '';
		dance(c);

		// no atlas chars
		var fr = c.frame;
		if(c.isAnimateAtlas || fr == null || fr.frame == null || fr.frame.width <= 0 || fr.frame.height <= 0)
		{
			c.destroy();
			return null;
		}
		var cw:Float = fr.frame.width;
		var ch:Float = fr.frame.height;
		if(fr.angle != 0)
		{
			var t:Float = cw;
			cw = ch;
			ch = t;
		}

		var base:Float = c.scale.x;
		var f:Float = Math.min(slotW / (cw * base), slotH / (ch * base));
		for (k in c.animOffsets.keys())
		{
			var o:Array<Dynamic> = c.animOffsets.get(k);
			c.animOffsets.set(k, [o[0] * f, o[1] * f]);
		}
		c.scale.set(base * f, base * f);
		c.updateHitbox();
		dance(c);

		fr = c.frame;
		var s:Float = c.scale.x;
		var lx:Float = fr.offset.x;
		if(c.flipX) lx = c.frameWidth - lx - cw;
		var ly:Float = fr.offset.y;
		var cx:Float = posX + (isPlayer ? w * 0.75 : w * 0.25);
		var floor:Float = posY + h - 18;
		c.x = cx - cw * s / 2 + c.offset.x - c.origin.x - (lx - c.origin.x) * s;
		c.y = floor - ch * s + c.offset.y - c.origin.y - (ly - c.origin.y) * s;
		c.scrollFactor.set();
		return c;
	}
	// meoooow!! i'm such a catgirl :3 nobody will know because nobody ever checks the source code.. nyaa!!! mrrp
	function tick(c:Character, hold:Float, elapsed:Float, beat:Int):Float
	{
		if(c == null) return 0;
		var anim:String = c.getAnimationName();
		if(anim != null && anim.startsWith('sing'))
		{
			hold += elapsed;
			if(hold >= c.singHoldTime())
			{
				dance(c);
				return 0;
			}
			return hold;
		}
		if(beat >= 0 && beat % Std.int(Math.max(1, c.danceEveryNumBeats)) == 0) dance(c);
		return 0;
	}

	// dance() does nothing in debug mode
	static function dance(c:Character):Void
	{
		if(c == null) return;
		c.debugMode = false;
		c.dance();
		c.debugMode = true;
	}

	override function destroy()
	{
		for (c in made)
		{
			if(c == null) continue;
			remove(c, true);
			c.destroy();
		}
		made.clear();
		bf = opp = null;
		super.destroy();
	}
}
