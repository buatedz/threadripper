package backend;

import flixel.input.keyboard.FlxKey;

// extra keys! all the numbers, the noteskin and the layouts are from leather engine
// line 1 is 1k, line 2 is 2k and so on
// want 22k? add a line to NOTES and BINDS and a number to SIZES, GAPS and OFFSETS, thats it
class ExtraKeys
{
	public static var SKIN:String = 'extraKeys/notes';
	public static var SPLASHES:String = 'extraKeys/splashes';

	// note names in the noteskin xml, left to right
	static var NOTES:Array<String> = [
		'square',
		'left right',
		'left square right',
		'left down up right',
		'left down square up right',
		'left up right left2 down2 right2',
		'left up right square left2 down2 right2',
		'left down up right left2 down2 up2 right2',
		'left down up right square left2 down2 up2 right2',
		'left down up right rup rdown left2 down2 up2 right2',
		'left down up right rup plus rdown left2 down2 up2 right2',
		'left down up right rleft rdown rup rright left2 down2 up2 right2',
		'left down up right rleft rright square rleft2 rright2 left2 down2 up2 right2',
		'left down up right rleft rright square plus rleft2 rright2 left2 down2 up2 right2',
		'left down up right rleft rright rup plus rup2 rleft2 rright2 left2 down2 up2 right2',
		'left down up right rleft rdown rup rright rleft2 rdown2 rup2 rright2 left2 down2 up2 right2',
		'left down up right plus rleft square rdown plus rup square rright plus left2 down2 up2 right2',
		'left down up right left2 down2 up2 right2 square plus rleft rdown rup rright rleft2 rdown2 rup2 rright2',
		'left down up right left2 down2 up2 right2 rup2 plus rdown2 rleft rdown rup rright rleft2 rdown2 rup2 rright2',
		'left down up right left2 down2 up2 right2 rleft2 rdown2 rup2 rright2 rleft rdown rup rright rleft2 rdown2 rup2 rright2',
		'left down up right left2 down2 up2 right2 rleft2 rdown2 plus rup2 rright2 rleft rdown rup rright rleft2 rdown2 rup2 rright2'
	];

	// default keys, people can change them in the controls menu
	static var BINDS:Array<String> = [
		'SPACE',
		'A D',
		'A SPACE D',
		'A S W D',
		'A S SPACE W D',
		'S D F J K L',
		'S D F SPACE J K L',
		'A S D F H J K L',
		'A S D F SPACE H J K L',
		'Q W E R V N U I O P',
		'Q W E R V SPACE N U I O P',
		'A S D F C V N M J K L SEMICOLON',
		'A S D F C V SPACE N M J K L SEMICOLON',
		'Q W E R S D F J K L U I O P',
		'Q W E R S D F SPACE J K L U I O P',
		'Q W E R A S D F H J K L U I O P',
		'Q W E R A S D F SPACE H J K L U I O P',
		'Q W E R A S D F V B H J K L U I O P',
		'Q W E R A S D F V SPACE B H J K L U I O P',
		'Q W E R A S D F C V N M H J K L U I O P',
		'Q W E R A S D F C V SPACE N M H J K L U I O P'
	];

	// how much smaller the notes get, how much closer together, and how far the whole thing moves right
	static var SIZES:Array<Float> = [0, 0, 0, 0, 0.06, 0.12, 0.15, 0.20, 0.22, 0.27, 0.31, 0.33, 0.35, 0.36, 0.37, 0.39, 0.41, 0.42, 0.43, 0.44, 0.45];
	static var GAPS:Array<Float> = [0, 0, 0, 0, -8, -11, -11, -12, -12, -12, -12, -12, -12, -12, -12, -12, -11, -11, -10, -10, -10];
	static var OFFSETS:Array<Float> = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 40, 40, 50, 50, 55, 70, 90, 105, 120, 135, 150];

	public static var MAX_KEYS(get, never):Int;
	static function get_MAX_KEYS():Int return NOTES.length;

	// how many keys a song has, 4 if the chart doesnt say
	public static function count(song:Dynamic):Int
	{
		if(song == null || song.keyCount == null) return 4;
		var keys:Int = Std.int(song.keyCount);
		return keys < 1 || keys > MAX_KEYS ? 4 : keys;
	}

	public static function note(keys:Int, lane:Int):String
		return NOTES[keys - 1].split(' ')[lane];

	// left and left2 share the same grey arrow
	public static function strum(keys:Int, lane:Int):String
		return note(keys, lane).replace('2', '');

	public static function sing(keys:Int, lane:Int):String
	{
		var name:String = note(keys, lane);
		if(name.contains('left')) return 'singLEFT';
		if(name.contains('down')) return 'singDOWN';
		if(name.contains('right')) return 'singRIGHT';
		return 'singUP'; // square and plus too
	}

	public static function scale(keys:Int):Float
		return 0.7 - SIZES[keys - 1];

	// side 0 is the opponent, 1 is you
	public static function strumX(keys:Int, lane:Int, side:Int, middle:Bool):Float
	{
		var width:Int = Std.int(157 * scale(keys)); // arrows are 157px wide in the png
		var x:Float = 100 - (keys - 4) * 16 + OFFSETS[keys - 1];
		if(keys >= 10) x += 30;
		x += lane * (width + 2 + GAPS[keys - 1]);

		if(!middle) return x + side * 640;
		return side == 1 ? x + 320 : x + 9999; // no room for the opponent on middlescroll, bye
	}

	// names of the binds, 4k uses the normal ones and 9k is '9k_0', '9k_1'...
	public static function binds(keys:Int):Array<String>
	{
		if(keys == 4) return ['note_left', 'note_down', 'note_up', 'note_right'];
		return [for (i in 0...keys) '${keys}k_$i'];
	}

	public static function addDefaultBinds()
	{
		for (keys in 1...MAX_KEYS + 1)
		{
			if(keys == 4) continue;
			var names:Array<String> = binds(keys);
			for (i => key in BINDS[keys - 1].split(' '))
			{
				ClientPrefs.keyBinds.set(names[i], [FlxKey.fromString(key)]);
				ClientPrefs.gamepadBinds.set(names[i], []);
			}
		}
	}
}
