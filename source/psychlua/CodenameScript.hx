package psychlua;

#if HSCRIPT_ALLOWED
import crowplexus.iris.Iris;
import crowplexus.hscript.Expr.Error as IrisError;
import crowplexus.hscript.Printer;
import psychlua.HScript.HScriptInfos;
import psychlua.ScriptEvents;

// codename style .hx: create/update/beatHit and event objects instead of psych's onCreate/goodNoteHit
// psych style .hx still goes through plain HScript, this only catches the other kind
class CodenameScript extends HScript
{
	static var psychStuff:EReg = ~/function\s+(onCreate|onCreatePost|onUpdate|onUpdatePost|goodNoteHit|opponentNoteHit|noteMiss|noteMissPress|onBeatHit|onStepHit|onSectionHit|onEndSong|onCountdownTick|onSpawnNote)\s*\(|Function_Stop|Function_Continue/;

	public static function isCodename(file:String):Bool
	{
		var code:String = try File.getContent(file) catch(e:Dynamic) null;
		return code != null && !psychStuff.match(code);
	}

	public function new(file:String)
	{
		super(null, file, null, true);
		set('Json', haxe.Json);
		set('Reflect', Reflect);
		set('Xml', Xml);
		set('Assets', openfl.utils.Assets);
		set('Application', lime.app.Application);
		set('window', lime.app.Application.current.window);
		set('Main', Main);
		set('BlendMode', {
			ADD: 'add', ALPHA: 'alpha', DARKEN: 'darken', DIFFERENCE: 'difference', ERASE: 'erase', HARDLIGHT: 'hardlight',
			INVERT: 'invert', LAYER: 'layer', LIGHTEN: 'lighten', MULTIPLY: 'multiply', NORMAL: 'normal', OVERLAY: 'overlay',
			SCREEN: 'screen', SHADER: 'shader', SUBTRACT: 'subtract'
		});

		set('FlxBasic', flixel.FlxBasic);
		set('FlxObject', flixel.FlxObject);
		set('FlxSound', flixel.sound.FlxSound);
		set('FlxAssets', flixel.system.FlxAssets);
		set('FlxGroup', flixel.group.FlxGroup);
		set('FlxTypedGroup', flixel.group.FlxGroup.FlxTypedGroup);
		set('FlxSpriteGroup', flixel.group.FlxSpriteGroup);
		set('FlxTypeText', flixel.addons.text.FlxTypeText);
		set('FlxPoint', Type.resolveClass('flixel.math._FlxPoint.FlxPoint_Impl_'));
		set('state', FlxG.state);

		set('engine', {name: 'Threadripper Engine', version: states.MainMenuState.threadripperVersion});
		set('GameOverSubstate', substates.GameOverSubstate);
		set('PauseSubState', substates.PauseSubState);
		set('PauseSubstate', substates.PauseSubState);
		set('FreeplayState', states.FreeplayState);
		set('MainMenuState', states.MainMenuState);
		set('StoryMenuState', states.StoryMenuState);
		set('TitleState', states.TitleState);
		set('HealthIcon', objects.HealthIcon);
		set('Strum', objects.StrumNote);
		set('StrumNote', objects.StrumNote);
		set('Boyfriend', objects.Character);
		set('CoolUtil', CoolUtil);
		set('keyCount', ExtraKeys.count(PlayState.SONG));

		set('CancellableEvent', CancellableEvent);
		set('NoteHitEvent', NoteHitEvent);
		set('NoteMissEvent', NoteMissEvent);
		set('__script__', this);

		try {
			returnValue = execute();
		} catch(e:IrisError) {
			var pos:HScriptInfos = cast {fileName: file, showLine: false};
			Iris.error(Printer.errorToString(e, false), pos);
			destroy();
			throw e;
		}
		run('new');
	}

	// codename doesnt yell when a callback is missing so neither do we
	public function run(func:String, ?args:Array<Dynamic>):Dynamic
	{
		if(interp == null || !exists(func)) return null;
		var ret = call(func, args);
		return ret != null ? ret.returnValue : null;
	}
}
#end
