package notefield.play;

// normal 4k arrows, every other key count is in backend/ExtraKeys.hx
class Lanes
{
	public static var NOTE_ANIMS:Array<String> = ['purple', 'blue', 'green', 'red'];
	public static var STRUM_ANIMS:Array<String> = ['arrowLEFT', 'arrowDOWN', 'arrowUP', 'arrowRIGHT'];
	public static var PRESS_ANIMS:Array<String> = ['left', 'down', 'up', 'right'];

	public static inline var SWAG_WIDTH:Float = 160 * 0.7;

	public static function strumX(lane:Int, side:Int, middle:Bool):Float
	{
		if(!middle) return (side == 0 ? 98 : 738) + SWAG_WIDTH * lane;
		if(side == 1) return 412 + SWAG_WIDTH * lane;
		// opponent gets split in half, two arrows on each side
		return lane < 2 ? 82 + SWAG_WIDTH * lane : 971 + SWAG_WIDTH * (lane - 2);
	}
}
