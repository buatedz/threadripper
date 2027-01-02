package states.editors;

import flixel.FlxSubState;
import flixel.util.FlxSave;
import flixel.util.FlxSort;
import flixel.util.FlxSpriteUtil;
import flixel.util.FlxStringUtil;
import flixel.util.FlxDestroyUtil;
import flixel.input.keyboard.FlxKey;

import lime.utils.Assets;
import lime.media.AudioBuffer;

import flash.media.Sound;
import flash.geom.Rectangle;

import haxe.Json;
import haxe.Exception;
import haxe.io.Bytes;
import sys.thread.Thread;

import states.editors.content.MetaNote;
import states.editors.content.Prompt;
import states.editors.content.*;

import backend.Song;
import backend.StageData;
import backend.Highscore;
import backend.Difficulty;

import objects.Character;
import objects.HealthIcon;
import objects.Note;
import objects.StrumNote;

using DateTools;

typedef UndoStruct = {
	var action:UndoAction;
	var data:Dynamic;
}

enum abstract UndoAction(String)
{
	var ADD_NOTE = 'Add Note';
	var DELETE_NOTE = 'Delete Note';
	var MOVE_NOTE = 'Move Note';
	var SELECT_NOTE = 'Select Note';
	var REPEAT_SECS = 'Repeat Sections';
	var DELETE_SECS = 'Delete Sections';
}

enum abstract ChartingTheme(String)
{
	var LIGHT = 'light';
	var DARK = 'dark';
	var DEFAULT = 'default';
	var CUSTOM = 'custom';
}

enum abstract WaveformTarget(String)
{
	var INST = 'inst';
	var PLAYER = 'voc';
	var OPPONENT = 'opp';
}

class ChartingState extends MusicBeatState implements PsychUIEventHandler.PsychUIEvent
{
	public static final defaultEvents:Array<Array<String>> =
	[
		['', "Nothing. Yep, that's right."], //Always leave this one empty pls
		['Dadbattle Spotlight', "Used in Dad Battle,\nValue 1: 0/1 = ON/OFF,\n2 = Target Dad\n3 = Target BF"],
		['Hey!', "Plays the \"Hey!\" animation from Bopeebo,\nValue 1: BF = Only Boyfriend, GF = Only Girlfriend,\nSomething else = Both.\nValue 2: Custom animation duration,\nleave it blank for 0.6s"],
		['Set GF Speed', "Sets GF head bopping speed,\nValue 1: 1 = Normal speed,\n2 = 1/2 speed, 4 = 1/4 speed etc.\nUsed on Fresh during the beatbox parts.\n\nWarning: Value must be integer!"],
		['Philly Glow', "Exclusive to Week 3\nValue 1: 0/1/2 = OFF/ON/Reset Gradient\n \nNo, i won't add it to other weeks."],
		['Kill Henchmen', "For Mom's songs, don't use this please, i love them :("],
		['Add Camera Zoom', "Used on MILF on that one \"hard\" part\nValue 1: Camera zoom add (Default: 0.015)\nValue 2: UI zoom add (Default: 0.03)\nLeave the values blank if you want to use Default."],
		['BG Freaks Expression', "Should be used only in \"school\" Stage!"],
		['Trigger BG Ghouls', "Should be used only in \"schoolEvil\" Stage!"],
		['Play Animation', "Plays an animation on a Character,\nonce the animation is completed,\nthe animation changes to Idle\n\nValue 1: Animation to play.\nValue 2: Character (Dad, BF, GF)"],
		['Camera Follow Pos', "Value 1: X\nValue 2: Y\n\nThe camera won't change the follow point\nafter using this, for getting it back\nto normal, leave both values blank."],
		['Alt Idle Animation', "Sets a specified postfix after the idle animation name.\nYou can use this to trigger 'idle-alt' if you set\nValue 2 to -alt\n\nValue 1: Character to set (Dad, BF or GF)\nValue 2: New postfix (Leave it blank to disable)"],
		['Screen Shake', "Value 1: Camera shake\nValue 2: HUD shake\n\nEvery value works as the following example: \"1, 0.05\".\nThe first number (1) is the duration.\nThe second number (0.05) is the intensity."],
		['Change Character', "Value 1: Character to change (Dad, BF, GF)\nValue 2: New character's name"],
		['Change Scroll Speed', "Value 1: Scroll Speed Multiplier (1 is default)\nValue 2: Time it takes to change fully in seconds."],
		['Set Property', "Value 1: Variable name\nValue 2: New value"],
		['Play Sound', "Value 1: Sound file name\nValue 2: Volume (Default: 1), ranges from 0 to 1"]
	];
	
	public static var keysArray:Array<FlxKey> = [ONE, TWO, THREE, FOUR, FIVE, SIX, SEVEN, EIGHT]; //Used for Vortex Editor
	public static var SHOW_EVENT_COLUMN = true;
	public static var GRID_COLUMNS_PER_PLAYER = 4;
	public static var GRID_PLAYERS = 2;
	public static var GRID_SIZE = 40;

	public var quantizations:Array<Int> = [
		4,
		8,
		12,
		16,
		20,
		24,
		32,
		48,
		64,
		96,
		192
	];
	public var quantColors:Array<FlxColor> = [
		0xFFDF0000,
		0xFF4040CF,
		0xFFAF00AF,
		0xFFFFAF00,
		0xFFFFFFFF,
		0xFFFFA0FF,
		0xFFFF6030,
		0xFF00CFCF,
		0xFF00CF00,
		0xFF9F9F9F,
		0xFF3F3F3F,
	];
	var curQuant(default, set):Int = 16;
	function set_curQuant(v:Int)
	{
		curQuant = v;
		updateVortexColor();
		return curQuant;
	}
	function updateVortexColor()
		vortexIndicator.color = quantColors[Std.int(FlxMath.bound(quantizations.indexOf(curQuant), 0, quantColors.length - 1))];

	var sectionFirstNoteID:Int = 0;
	var sectionFirstEventID:Int = 0;
	var curSec:Int = 0;

	var chartEditorSave:FlxSave;
	var mainBox:PsychUIBox;
	var mainBoxPosition:FlxPoint = FlxPoint.get(660, 25);
	var infoBox:PsychUIBox;
	var infoBoxPosition:FlxPoint = FlxPoint.get(990, 25);
	var npsBox:PsychUIBox;
	var npsBoxPosition:FlxPoint = FlxPoint.get(964, 480);
	var lilBox:PsychUIBox;
	var lilBoxPosition:FlxPoint = FlxPoint.get(20, 470);
	var upperBox:PsychUIBox;
	
	var camUI:FlxCamera;

	var prevGridBg:ChartingGridSprite;
	var gridBg:ChartingGridSprite;
	var nextGridBg:ChartingGridSprite;
	var waveformSprite:FlxSprite;
	var scrollY:Float = 0;
	
	var zoomList:Array<Float> = [
		0.25,
		0.5,
		1,
		2,
		3,
		4,
		6,
		8,
		12,
		16,
		24
	];
	var curZoom:Float = 1;

	var mustHitIndicator:FlxSprite;
	var eventIcon:FlxSprite;
	var icons:Array<HealthIcon> = [];

	var events:Array<EventMetaNote> = [];
	// only whats around the screen (plus selected stuff), the rest of the chart is packed in pack
	var notes:Array<MetaNote> = [];
	var pack:NotePack = null;
	var readPack:NotePack = null;
	static var keptPack:NotePack = null;
	static var repeatKeep:Bool = true;
	static var repeatMust:Bool = false;
	static var repeatGf:Bool = false;
	var previewExtra:Array<MetaNote>;
	static var keptSong:Dynamic = null;

	var behindRenderedNotes:FlxTypedGroup<MetaNote> = new FlxTypedGroup<MetaNote>();
	var curRenderedNotes:FlxTypedGroup<MetaNote> = new FlxTypedGroup<MetaNote>();
	var movingNotes:FlxTypedGroup<MetaNote> = new FlxTypedGroup<MetaNote>();
	var noteDraw:EditorNoteDraw;
	var eventLockOverlay:FlxSprite;
	var vortexIndicator:FlxSprite;
	var strumLineNotes:FlxTypedGroup<StrumNote> = new FlxTypedGroup<StrumNote>();
	var dummyArrow:FlxSprite;
	var isMovingNotes:Bool = false;
	var movingNotesLastData:Int = 0;
	var movingNotesLastY:Float = 0;
	
	var vocals:FlxSound = new FlxSound();
	var opponentVocals:FlxSound = new FlxSound();

	var timeLine:FlxSprite;
	var infoText:FlxText;

	var outputTxt:FlxText;

	var selectionStart:FlxPoint = FlxPoint.get();
	var selectionBox:FlxSprite;

	var _shouldReset:Bool = true;
	public function new(?shouldReset:Bool = true)
	{
		this._shouldReset = shouldReset;
		super();
	}

	var bg:FlxSprite;
	var theme:ChartingTheme = DEFAULT;

	var copiedNotes:Array<Dynamic> = [];
	var copiedEvents:Array<Dynamic> = [];
	
	var _keysPressedBuffer:Array<Bool> = [];

	var tipBg:FlxSprite;
	var fullTipText:FlxText;
	
	var vortexEnabled:Bool = false;
	var waveformEnabled:Bool = false;
	var waveformTarget:WaveformTarget = INST;

	var readOnStart:String = null;
	override function create()
	{
		// back from a song started in here
		notefield.Playfield.giveBack(PlayState.SONG);
		if(keptPack != null && PlayState.SONG != null && keptSong != null && (keptSong == PlayState.SONG
			|| (keptSong.song == PlayState.SONG.song && keptSong.notes.length == PlayState.SONG.notes.length)))
			pack = keptPack;
		keptPack = null;
		keptSong = null;

		#if sys
		if(Song.notesStripped && Song.chartPath != null && FileSystem.exists(notefield.chart.ThrChart.diskPath(Song.chartPath)))
		{
			// playstate loaded this without notes, read em back on a thread
			readOnStart = Song.chartPath;
			Song.notesStripped = false;
		}
		#end
		if(Difficulty.list.length < 1) Difficulty.resetList();
		GRID_COLUMNS_PER_PLAYER = ExtraKeys.count(PlayState.SONG);
		// smaller squares so all the lanes fit
		GRID_SIZE = Std.int(FlxMath.bound(700 / (GRID_COLUMNS_PER_PLAYER * GRID_PLAYERS + 1), 20, 40));
		_keysPressedBuffer.resize(keysArray.length);
		EditorFont.apply();

		if(_shouldReset) Conductor.songPosition = 0;
		persistentUpdate = false;
		FlxG.mouse.visible = true;
		FlxG.sound.list.add(vocals);
		FlxG.sound.list.add(opponentVocals);

		vocals.autoDestroy = false;
		vocals.looped = true;
		opponentVocals.autoDestroy = false;
		opponentVocals.looped = true;

		initPsychCamera();
		camUI = new FlxCamera();
		camUI.bgColor.alpha = 0;
		FlxG.cameras.add(camUI, false);

		chartEditorSave = new FlxSave();
		chartEditorSave.bind('chart_editor_data', CoolUtil.getSavePath());

		bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.scrollFactor.set();
		add(bg);

		if(chartEditorSave.data.vortex != null) vortexEnabled = chartEditorSave.data.vortex;

		if(chartEditorSave.data.customBgColor == null) chartEditorSave.data.customBgColor = '303030';
		if(chartEditorSave.data.customGridColors == null || chartEditorSave.data.customGridColors.length < 2)
			chartEditorSave.data.customGridColors = ['DFDFDF', 'BFBFBF'];
		if(chartEditorSave.data.customNextGridColors == null || chartEditorSave.data.customNextGridColors.length < 2)
			chartEditorSave.data.customNextGridColors = ['5F5F5F', '4A4A4A'];
		
		changeTheme(chartEditorSave.data.theme != null ? chartEditorSave.data.theme : DEFAULT, false);

		createGrids();

		waveformSprite = new FlxSprite(gridBg.x + (SHOW_EVENT_COLUMN ? GRID_SIZE : 0), 0).makeGraphic(1, 1, 0x00FFFFFF);
		waveformSprite.scrollFactor.x = 0;
		waveformSprite.visible = false;
		add(waveformSprite);

		dummyArrow = new FlxSprite().makeGraphic(1, 1, FlxColor.WHITE);
		dummyArrow.setGraphicSize(GRID_SIZE, GRID_SIZE);
		dummyArrow.updateHitbox();
		dummyArrow.scrollFactor.x = 0;
		add(dummyArrow);

		vortexIndicator = new FlxSprite(gridBg.x - GRID_SIZE, FlxG.height/2).loadGraphic(Paths.image('editors/vortex_indicator'));
		vortexIndicator.setGraphicSize(GRID_SIZE);
		vortexIndicator.updateHitbox();
		vortexIndicator.scrollFactor.set();
		vortexIndicator.active = false;
		updateVortexColor();
		add(vortexIndicator);
		add(strumLineNotes);

		add(behindRenderedNotes);
		add(curRenderedNotes);
		// the batcher draws these, they dont update anyway
		behindRenderedNotes.visible = curRenderedNotes.visible = false;
		behindRenderedNotes.active = curRenderedNotes.active = false;
		noteDraw = new EditorNoteDraw();
		noteDraw.groups = [behindRenderedNotes, curRenderedNotes];
		noteDraw.ed = this;
		add(noteDraw);
		add(movingNotes);

		eventLockOverlay = new FlxSprite(gridBg.x, 0).makeGraphic(1, 1, FlxColor.BLACK);
		eventLockOverlay.alpha = 0.6;
		eventLockOverlay.visible = false;
		eventLockOverlay.scrollFactor.x = 0;
		eventLockOverlay.scale.x = GRID_SIZE;
		eventLockOverlay.updateHitbox();
		add(eventLockOverlay);

		timeLine = new FlxSprite(gridBg.x, 0).makeGraphic(1, 1, FlxColor.WHITE);
		timeLine.setGraphicSize(Std.int(gridBg.width), 4);
		timeLine.updateHitbox();
		timeLine.screenCenter(Y);
		timeLine.scrollFactor.set();
		add(timeLine);
		
		var startX:Float = gridBg.x;
		var startY:Float = FlxG.height/2;
		vortexIndicator.visible = strumLineNotes.visible = strumLineNotes.active = vortexEnabled;
		if(SHOW_EVENT_COLUMN) startX += GRID_SIZE;

		for (i in 0...Std.int(GRID_PLAYERS * GRID_COLUMNS_PER_PLAYER))
		{
			var note:StrumNote = new StrumNote(startX + (GRID_SIZE * i), startY, i % GRID_COLUMNS_PER_PLAYER, 0);
			note.useExtraKeys(GRID_COLUMNS_PER_PLAYER);
			note.scrollFactor.set();
			note.playAnim('static');
			note.alpha = 0.4;
			note.updateHitbox();
			if(note.width > note.height)
				note.setGraphicSize(GRID_SIZE);
			else
				note.setGraphicSize(0, GRID_SIZE);
	
			note.updateHitbox();
			note.x += GRID_SIZE/2 - note.width/2;
			note.y += GRID_SIZE/2 - note.height/2;
			strumLineNotes.add(note);
		}

		var columns:Int = 0;
		var iconX:Float = gridBg.x;
		var iconY:Float = 50;
		if(SHOW_EVENT_COLUMN)
		{
			eventIcon = new FlxSprite(0, iconY).loadGraphic(Paths.image('editors/eventIcon'));
			eventIcon.antialiasing = ClientPrefs.data.antialiasing;
			eventIcon.alpha = 0.6;
			eventIcon.setGraphicSize(30, 30);
			eventIcon.updateHitbox();
			eventIcon.scrollFactor.set();
			add(eventIcon);
			eventIcon.x = iconX + (GRID_SIZE * 0.5) - eventIcon.width/2;
			iconX += GRID_SIZE;

			columns++;
		}

		mustHitIndicator = FlxSpriteUtil.drawTriangle(new FlxSprite(0, iconY - 20).makeGraphic(16, 16, FlxColor.TRANSPARENT), 0, 0, 16);
		mustHitIndicator.scrollFactor.set();
		mustHitIndicator.flipY = true;
		mustHitIndicator.offset.x += mustHitIndicator.width/2;
		add(mustHitIndicator);

		var gridStripes:Array<Int> = [];
		for (i in 0...GRID_PLAYERS)
		{
			if(columns > 0) gridStripes.push(columns);
			columns += GRID_COLUMNS_PER_PLAYER;

			var icon:HealthIcon = new HealthIcon();
			icon.autoAdjustOffset = false;
			icon.y = iconY;
			icon.alpha = 0.6;
			icon.scrollFactor.set();
			icon.scale.set(0.3, 0.3);
			icon.updateHitbox();
			icon.ID = i+1;
			add(icon);
			icons.push(icon);
			
			icon.x = iconX + GRID_SIZE * (GRID_COLUMNS_PER_PLAYER/2) - icon.width/2;
			iconX += GRID_SIZE * GRID_COLUMNS_PER_PLAYER;
		}
		prevGridBg.stripes = nextGridBg.stripes = gridBg.stripes = gridStripes;
		
		selectionBox = new FlxSprite().makeGraphic(1, 1, FlxColor.CYAN);
		selectionBox.alpha = 0.4;
		selectionBox.blend = ADD;
		selectionBox.scrollFactor.set();
		selectionBox.visible = false;
		add(selectionBox);

		infoBox = new PsychUIBox(infoBoxPosition.x, infoBoxPosition.y, 270, 400, ['Information']);
		infoBox.scrollFactor.set();
		infoBox.cameras = [camUI];
		infoText = new FlxText(15, 15, 255, '', 16);
		infoText.scrollFactor.set();
		infoBox.getTab('Information').menu.add(infoText);
		add(infoBox);

		npsBox = new PsychUIBox(npsBoxPosition.x, npsBoxPosition.y, 310, 200, ['NPS Graph']);
		npsBox.scrollFactor.set();
		npsBox.cameras = [camUI];
		npsBox.visible = chartEditorSave.data.npsGraph != false;
		add(npsBox);
		if(chartEditorSave.data.npsBoxPos != null && chartEditorSave.data.npsBoxPos.length > 1)
			npsBox.setPosition(chartEditorSave.data.npsBoxPos[0], chartEditorSave.data.npsBoxPos[1]);
		if(chartEditorSave.data.npsBoxMin == true) npsBox.isMinimized = true;

		npsGraph = new ChartNpsGraph(npsBox.x, npsBox.y + npsBox.tabHeight, 310, 180);
		npsGraph.cameras = [camUI];
		npsGraph.box = npsBox;
		npsGraph.getNotes = () -> notes;
		npsGraph.getPack = () -> pack;
		npsGraph.getLength = () -> FlxG.sound.music != null ? FlxG.sound.music.length : 0;
		npsGraph.onSeek = seekTo;
		add(npsGraph);

		lilBox = new PsychUIBox(lilBoxPosition.x, lilBoxPosition.y, 300, 190, ['Lil Chars']);
		lilBox.scrollFactor.set();
		lilBox.cameras = [camUI];
		lilBox.visible = chartEditorSave.data.lilChars != false;
		add(lilBox);
		if(chartEditorSave.data.lilBoxPos != null && chartEditorSave.data.lilBoxPos.length > 1)
			lilBox.setPosition(chartEditorSave.data.lilBoxPos[0], chartEditorSave.data.lilBoxPos[1]);
		if(chartEditorSave.data.lilBoxMin == true) lilBox.isMinimized = true;

		lilChars = new ChartLilChars(lilBox.x, lilBox.y + lilBox.tabHeight, 300, 170);
		lilChars.cameras = [camUI];
		lilChars.box = lilBox;
		lilChars.getEvents = () -> events;
		add(lilChars);

		mainBox = new PsychUIBox(mainBoxPosition.x, mainBoxPosition.y, 300, 470, ['Song', 'Data', 'Section', 'Note', 'Events', 'Spam', 'Charting']);
		mainBox.selectedName = 'Song';
		mainBox.scrollFactor.set();
		mainBox.cameras = [camUI];
		add(mainBox);


		// save data positions for the UI boxes
		if(chartEditorSave.data.mainBoxPos != null && chartEditorSave.data.mainBoxPos.length > 1)
			mainBox.setPosition(chartEditorSave.data.mainBoxPos[0], chartEditorSave.data.mainBoxPos[1]);
		if(chartEditorSave.data.infoBoxPos != null && chartEditorSave.data.infoBoxPos.length > 1)
			infoBox.setPosition(chartEditorSave.data.infoBoxPos[0], chartEditorSave.data.infoBoxPos[1]);

		upperBox = new PsychUIBox(40, 40, 330, 300, ['File', 'Edit', 'View']);
		upperBox.scrollFactor.set();
		upperBox.isMinimized = true;
		upperBox.minimizeOnFocusLost = true;
		upperBox.canMove = false;
		upperBox.cameras = [camUI];
		upperBox.bg.visible = false;
		add(upperBox);

		outputTxt = new FlxText(25, FlxG.height - 50, FlxG.width - 50, '', 20);
		outputTxt.borderSize = 2;
		outputTxt.borderStyle = OUTLINE_FAST;
		outputTxt.scrollFactor.set();
		outputTxt.cameras = [camUI];
		outputTxt.alpha = 0;
		add(outputTxt);

		if(PlayState.SONG == null) //Atleast try to avoid crashes
		{
			openNewChart();
		}

		updateJsonData();
		
		// TABS
		////// for main box
		addChartingTab();
		addDataTab();
		addEventsTab();
		addNoteTab();
		addSectionTab();
		addSongTab();
		addSpamTab();
		
		////// for upper box
		addFileTab();
		addEditTab();
		addViewTab();
		//

		loadMusic();
		reloadNotesDropdowns();
		if(!_shouldReset)
		{
			vocals.time = opponentVocals.time = FlxG.sound.music.time = Conductor.songPosition - Conductor.offset;
			if(FlxG.sound.music.time >= vocals.length)
				vocals.pause();
			if(FlxG.sound.music.time >= opponentVocals.length)
				opponentVocals.pause();
		}

		if(readOnStart != null)
		{
			readChartAsync(readOnStart, function(song:SwagSong)
			{
				loadChart(song);
				_cacheSections();
				reloadNotes();
				onChartLoaded();
				updateHeads(true);
				loadSection();
			});
			readOnStart = null;
		}
		reloadNotes();
		updateGridVisibility();

		// CHARACTERS FOR THE DROP DOWNS
		var gameOverCharacters:Array<String> = loadFileList('characters/');
		var characterList:Array<String> = gameOverCharacters.filter((name:String) -> (!name.endsWith('-dead') && !name.endsWith('-death')));
		playerDropDown.list = characterList;
		opponentDropDown.list = characterList;
		girlfriendDropDown.list = characterList;

		gameOverCharacters.insert(0, '');
		gameOverCharacters.sort(function(a:String, b:String)
		{
			if((a == '' || a.endsWith('-dead') || a.endsWith('-death')) && !(b == '' || b.endsWith('-dead') || b.endsWith('-death'))) return -1; //Prioritize "-dead" or "-death" characters
			return 0;
		});
		gameOverCharDropDown.list = gameOverCharacters;

		stageDropDown.list = loadFileList('stages/', 'data/stageList.txt');
		onChartLoaded();

		var tipText:FlxText = new FlxText(FlxG.width - 210, FlxG.height - 30, 200, 'Press F1 for Help', 20);
		tipText.cameras = [camUI];
		tipText.setFormat(null, 16, FlxColor.WHITE, RIGHT);
		tipText.borderColor = FlxColor.BLACK;
		tipText.scrollFactor.set();
		tipText.borderSize = 1;
		tipText.active = false;
		add(tipText);

		tipBg = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		tipBg.cameras = [camUI];
		tipBg.scale.set(FlxG.width, FlxG.height);
		tipBg.updateHitbox();
		tipBg.scrollFactor.set();
		tipBg.visible = tipBg.active = false;
		tipBg.alpha = 0.6;
		add(tipBg);
		
		fullTipText = new FlxText(0, 0, FlxG.width - 200);
		fullTipText.setFormat(Paths.font('jetbrains.ttf'), 24, FlxColor.WHITE, CENTER);
		fullTipText.cameras = [camUI];
		fullTipText.scrollFactor.set();
		fullTipText.visible = fullTipText.active = false;
		fullTipText.text = [
			"W/S/Mouse Wheel - Move Conductor's Time",
			"A/D - Change Sections",
			"Q/E - Decrease/Increase Note Sustain Length",
			"Hold Shift/Alt to Increase/Decrease move by 4x",
			"",
			"F12 - Preview Chart",
			"Enter - Playtest Chart",
			"Space - Stop/Resume song",
			"",
			"Alt + Click - Select Note(s)",
			"Shift + Click - Select/Unselect Note(s)",
			"Right Click - Selection Box",
			"",
			"R - Reset Section",
			"Shift + R - Go Back to the Start of the Song",
			"Z/X - Zoom in/out",
			"Left/Right - Change Snap",
			#if FLX_PITCH
			"Left Bracket / Right Bracket - Change Song Playback Rate",
			"ALT + Left Bracket / Right Bracket - Reset Song Playback Rate",
			#end
			"",
			"Ctrl + Z - Undo",
			"Ctrl + Y - Redo",
			"Ctrl + X - Cut Selected Notes",
			"Ctrl + C - Copy Selected Notes",
			"Ctrl + V - Paste Copied Notes",
			"Ctrl + A - Select all in current Section",
			"Ctrl + S - Quicksave",
		].join('\n');
		fullTipText.screenCenter();
		add(fullTipText);
		super.create();
	}

	var gridColors:Array<FlxColor>;
	var gridColorsOther:Array<FlxColor>;
	function changeTheme(changeTo:ChartingTheme, ?doSave:Bool = true)
	{
		var oldTheme:ChartingTheme = theme;
		theme = changeTo;
		chartEditorSave.data.theme = changeTo;
		if(doSave) chartEditorSave.flush();

		switch(theme)
		{
			case LIGHT:
				bg.color = 0xFFA0A0A0;
				gridColors = [0xFFDFDFDF, 0xFFBFBFBF];
				gridColorsOther = [0xFF5F5F5F, 0xFF4A4A4A];
			case DARK:
				bg.color = 0xFF222222;
				gridColors = [0xFF3F3F3F, 0xFF2F2F2F];
				gridColorsOther = [0xFF1F1F1F, 0xFF111111];
			case CUSTOM:
				bg.color = CoolUtil.colorFromString(chartEditorSave.data.customBgColor);
				gridColors = [CoolUtil.colorFromString(chartEditorSave.data.customGridColors[0]), CoolUtil.colorFromString(chartEditorSave.data.customGridColors[1])];
				gridColorsOther = [CoolUtil.colorFromString(chartEditorSave.data.customNextGridColors[0]), CoolUtil.colorFromString(chartEditorSave.data.customNextGridColors[1])];
			default:
				bg.color = 0xFF303030;
				gridColors = [0xFFDFDFDF, 0xFFBFBFBF];
				gridColorsOther = [0xFF5F5F5F, 0xFF4A4A4A];
		}

		if(theme != oldTheme || theme == CUSTOM)
		{
			if(gridBg != null)
			{
				gridBg.loadGrid(gridColors[0], gridColors[1]);
				gridBg.vortexLineEnabled = vortexEnabled;
				gridBg.vortexLineSpace = GRID_SIZE * 4 * curZoom;
			}
			if(prevGridBg != null)
			{
				prevGridBg.loadGrid(gridColorsOther[0], gridColorsOther[1]);
				prevGridBg.vortexLineEnabled = vortexEnabled;
				prevGridBg.vortexLineSpace = GRID_SIZE * 4 * curZoom;
			}
			if(nextGridBg != null)
			{
				nextGridBg.loadGrid(gridColorsOther[0], gridColorsOther[1]);
				nextGridBg.vortexLineEnabled = vortexEnabled;
				nextGridBg.vortexLineSpace = GRID_SIZE * 4 * curZoom;
			}
		}
	}

	function openNewChart()
	{
		var song:SwagSong = {
			song: 'Test',
			notes: [],
			events: [],
			bpm: 150,
			needsVoices: true,
			speed: 1,
			offset: 0,

			player1: 'bf',
			player2: 'dad',
			gfVersion: 'gf',
			stage: 'stage',
			format: 'psych_v1'
		};
		Song.chartPath = null;
		loadChart(song);
	}

	// the grid only gets made once, so a different key count needs a fresh editor
	function restartEditor(goToStart:Bool)
	{
		keptPack = pack;
		keptSong = PlayState.SONG;
		MusicBeatState.switchState(new ChartingState(goToStart));
	}

	function changeKeyCount(keys:Int)
	{
		updateChartData();
		checkInAll();
		pack = pack.withKeys(keys);
		PlayState.SONG.keyCount = keys;
		restartEditor(false);
	}

	function prepareReload()
	{
		if(ExtraKeys.count(PlayState.SONG) != GRID_COLUMNS_PER_PLAYER)
		{
			restartEditor(true);
			return;
		}
		updateJsonData();
		loadMusic();
		reloadNotes();
		onChartLoaded();
		updateHeads(true);
		
		Conductor.songPosition = 0;
		if(FlxG.sound.music != null) FlxG.sound.music.time = 0;
		curSec = 0;
		loadSection();
		forceDataUpdate = true;
	}

	function onChartLoaded()
	{
		if(PlayState.SONG == null) return;

		// SONG TAB
		songNameInputText.text = PlayState.SONG.song;
		allowVocalsCheckBox.checked = (PlayState.SONG.needsVoices != false); //If the song for some reason does not have this value, it will be set to true

		bpmStepper.value = PlayState.SONG.bpm;
		scrollSpeedStepper.value = PlayState.SONG.speed;
		audioOffsetStepper.value = Reflect.hasField(PlayState.SONG, 'offset') ? PlayState.SONG.offset : 0;
		Conductor.offset = audioOffsetStepper.value;

		playerDropDown.selectedLabel = PlayState.SONG.player1;
		opponentDropDown.selectedLabel = PlayState.SONG.player2;
		girlfriendDropDown.selectedLabel = PlayState.SONG.gfVersion;
		stageDropDown.selectedLabel = PlayState.SONG.stage;
		StageData.loadDirectory(PlayState.SONG);

		// DATA TAB
		gameOverCharDropDown.selectedLabel = PlayState.SONG.gameOverChar;
		gameOverSndInputText.text = PlayState.SONG.gameOverSound;
		gameOverLoopInputText.text = PlayState.SONG.gameOverLoop;
		gameOverRetryInputText.text = PlayState.SONG.gameOverEnd;

		noRGBCheckBox.checked = (PlayState.SONG.disableNoteRGB == true);

		noteTextureInputText.text = PlayState.SONG.arrowSkin;
		noteSplashesInputText.text = PlayState.SONG.splashSkin;
		makeSplitPicker();
	}
	
	var noteSelectionSine:Float = 0;
	var selectedNotes:Array<MetaNote> = [];
	var ignoreClickForThisFrame:Bool = false;
	var outputAlpha:Float = 0;
	var songFinished:Bool = false;

	var fileDialog:FileDialogHandler = new FileDialogHandler();
	var lastFocus:PsychUIInputText;


	var lastBeatHit:Int = 0;
	override function update(elapsed:Float)
	{
		MetaNote.frame++;
		if(saver != null) checkSaver(elapsed);
		if(jobRunning)
		{
			pollJob();
			lastFocus = PsychUIInputText.focusOn;
			return;
		}
		if(!fileDialog.completed)
		{
			lastFocus = PsychUIInputText.focusOn;
			return;
		}

		for (num => key in keysArray)
			_keysPressedBuffer[num] = FlxG.keys.checkStatus(key, JUST_PRESSED);
		updateSpamTab();

		ClientPrefs.toggleVolumeKeys(PsychUIInputText.focusOn == null);

		var lastTime:Float = Conductor.songPosition;
		outputAlpha = Math.max(0, outputAlpha - elapsed);
		var holdingAlt:Bool = FlxG.keys.pressed.ALT;
		if(FlxG.sound.music != null)
		{
			if(PsychUIInputText.focusOn == null) //If not typing anything
			{
				if(FlxG.keys.justPressed.F12)
				{
					super.update(elapsed);
					openEditorPlayState();
					lastFocus = PsychUIInputText.focusOn;
					return;
				}
				else if(FlxG.keys.justPressed.F1)
				{
					var vis:Bool = !fullTipText.visible;
					tipBg.visible = tipBg.active = fullTipText.visible = fullTipText.active = vis;
				}

				var goingBack:Bool = false;
				if(FlxG.keys.pressed.RBRACKET || (FlxG.keys.pressed.LBRACKET && (goingBack = true)))
				{
					if(holdingAlt)
					{
						if(playbackRate != 1)
						{
							playbackRate = 1;
							setPitch();
						}
					}
					else
					{
						playbackRate = FlxMath.bound(playbackRate + elapsed * (!goingBack ? 1 : -1), playbackSlider.min, playbackSlider.max);
						setPitch();
					}
					playbackSlider.value = playbackRate;
				}

				if(vortexEnabled && _keysPressedBuffer.contains(true))
				{
					var typeSelected:String = noteTypes[noteTypeDropDown.selectedIndex];
					if(typeSelected != null)
					{
						typeSelected = typeSelected.trim();
						if(typeSelected.length < 1) typeSelected = null;
					}

					var sectionStart:Float = cachedSectionTimes[curSec];
					var strumTime:Float = Conductor.songPosition - sectionStart;
					strumTime -= strumTime % (Conductor.stepCrochet * 16 / curQuant);
					strumTime += sectionStart;

					trace('Vortex editor press at time: $strumTime');
					var deletedNotes:Array<MetaNote> = [];
					var addedNotes:Array<MetaNote> = [];
					liveCur();
					for (num => press in _keysPressedBuffer)
					{
						if(!press || num >= GRID_COLUMNS_PER_PLAYER * GRID_PLAYERS) continue;

						// Try to find a note to delete first
						var didDelete:Bool = false;
						for (note in curRenderedNotes)
						{
							if(note == null || note.isEvent) continue;

							if(note.songData[1] == num && Math.abs(strumTime - note.strumTime) < 1)
							{
								deletedNotes.push(note);
								didDelete = true;
								break;
							}
						}

						if(didDelete) continue;

						// If no notes were found, add a new in its place
						var didAdd:Bool = false;
						var noteSetupData:Array<Dynamic> = [strumTime, num, 0];
						if(typeSelected != null) noteSetupData.push(typeSelected);
	
						var noteAdded:MetaNote = createNote(noteSetupData);
						for (num in sectionFirstNoteID...notes.length)
						{
							var note = notes[num];
							if(note.strumTime >= strumTime)
							{
								notes.insert(num, noteAdded);
								didAdd = true;
								break;
							}
						}
						if(!didAdd) notes.push(noteAdded);
						addedNotes.push(noteAdded);
					}

					if(deletedNotes.length > 0)
					{
						var wasSelected:Bool = false;
						for (note in deletedNotes)
						{
							if(selectedNotes.contains(note))
							{
								selectedNotes.remove(note);
								wasSelected = true;
							}
							notes.remove(note);
						}
						if(wasSelected) onSelectNote();
						addUndoAction(DELETE_NOTE, {notes: deletedNotes});
					}
					if(addedNotes.length > 0)
						addUndoAction(ADD_NOTE, {notes: addedNotes});

					softReloadNotes(true);
				}
				else if(FlxG.keys.justPressed.A != FlxG.keys.justPressed.D && !holdingAlt)
				{
					if(FlxG.sound.music.playing)
						setSongPlaying(false);

					var shiftAdd:Int = FlxG.keys.pressed.SHIFT ? 4 : 1;

					if(FlxG.keys.justPressed.A)
					{
						if(curSec - shiftAdd < 0) shiftAdd = curSec;

						if(shiftAdd > 0)
						{
							loadSection(curSec - shiftAdd);
							Conductor.songPosition = FlxG.sound.music.time = cachedSectionTimes[curSec] - Conductor.offset + 0.000001;
						}
					}
					else if(FlxG.keys.justPressed.D)
					{
						if(curSec + shiftAdd >= PlayState.SONG.notes.length) shiftAdd = PlayState.SONG.notes.length - curSec - 1;
						
						if(shiftAdd > 0)
						{
							loadSection(curSec + shiftAdd);
							Conductor.songPosition = FlxG.sound.music.time = cachedSectionTimes[curSec] - Conductor.offset + 0.000001;
						}
					}
				}
				else if(FlxG.keys.justPressed.HOME)
				{
					setSongPlaying(false);
					Conductor.songPosition = FlxG.sound.music.time = 0;
					loadSection(0);
				}
				else if(FlxG.keys.justPressed.END)
				{
					setSongPlaying(false);
					Conductor.songPosition = FlxG.sound.music.time = FlxG.sound.music.length - 1;
					loadSection(PlayState.SONG.notes.length - 1);
				}
				else if(FlxG.keys.justPressed.R)
				{
					var timeToGoBack:Float = 0;
					if(!FlxG.keys.pressed.SHIFT) timeToGoBack = cachedSectionTimes[curSec] + (curSec > 0 ? 0.000001 : 0);
					else loadSection(0);
					Conductor.songPosition = FlxG.sound.music.time = vocals.time = opponentVocals.time = timeToGoBack;
				}
				else if(FlxG.keys.pressed.W != FlxG.keys.pressed.S || FlxG.mouse.wheel != 0)
				{
					if(FlxG.sound.music.playing)
						setSongPlaying(false);

					if(mouseSnapCheckBox.checked && FlxG.mouse.wheel != 0)
					{
						var snap:Float = Conductor.stepCrochet / (curQuant/16) / curZoom;
						var timeAdd:Float = (FlxG.keys.pressed.SHIFT ? 4 : 1) / (holdingAlt ? 4 : 1) * -FlxG.mouse.wheel * snap;
						var time:Float = Math.round((FlxG.sound.music.time + timeAdd) / snap) * snap;
						if(time > 0) time += 0.000001; //goes at the start of a section more properly
						FlxG.sound.music.time = time;
					}
					else
					{
						var speedMult:Float = (FlxG.keys.pressed.SHIFT ? 4 : 1) / (holdingAlt ? 4 : 1);
						// w/s goes at a fixed ms rate like pre-reset, so faster bpm = faster grid
						var add:Float = FlxG.mouse.wheel != 0 ? Conductor.crochet * speedMult * 6 : 700 * speedMult;
						if(FlxG.keys.pressed.W || FlxG.mouse.wheel > 0)
							FlxG.sound.music.time -= add * elapsed / curZoom;
						else if(FlxG.keys.pressed.S || FlxG.mouse.wheel < 0)
							FlxG.sound.music.time += add * elapsed / curZoom;
					}

					FlxG.sound.music.time = FlxMath.bound(FlxG.sound.music.time, 0, FlxG.sound.music.length - 1);
					if(FlxG.sound.music.playing) setSongPlaying(!FlxG.sound.music.playing);
				}
				else if(FlxG.keys.justPressed.SPACE)
				{
					setSongPlaying(!FlxG.sound.music.playing);
				}
			}

			if(!songFinished) Conductor.songPosition = FlxMath.bound(FlxG.sound.music.time + Conductor.offset, 0, FlxG.sound.music.length - 1);
			updateScrollY();
		}

		super.update(elapsed);
		
		if(songFinished)
		{
			onSongComplete();
			lastTime = FlxG.sound.music.time;
			songFinished = false;
		}
		else if(FlxG.sound.music != null)
		{
			if(FlxG.sound.music.time >= vocals.length)
				vocals.pause();
			if(FlxG.sound.music.time >= opponentVocals.length)
				opponentVocals.pause();

			while(curSec > 0 && Conductor.songPosition < cachedSectionTimes[curSec])
				loadSection(curSec - 1);
			while(curSec < cachedSectionTimes.length - 1 && Conductor.songPosition >= cachedSectionTimes[curSec + 1])
				loadSection(curSec + 1);
		}

		if(PsychUIInputText.focusOn == null && lastFocus == null)
		{
			var doCut:Bool = false;
			var canContinue:Bool = true;
			if(FlxG.keys.justPressed.ENTER)
			{
				goToPlayState();
				return;
			}
			else if(FlxG.keys.pressed.CONTROL && !isMovingNotes && (FlxG.keys.justPressed.Z || FlxG.keys.justPressed.Y || FlxG.keys.justPressed.X ||
				FlxG.keys.justPressed.C || FlxG.keys.justPressed.V || FlxG.keys.justPressed.A || FlxG.keys.justPressed.S))
			{
				canContinue = false;
				if(FlxG.keys.justPressed.Z)
					undo();
				else if(FlxG.keys.justPressed.Y)
					redo();
				else if((doCut = FlxG.keys.justPressed.X) || FlxG.keys.justPressed.C) // Cut (Ctrl + X) and Copy (Ctrl + C)
				{
					if(selectedNotes.length > 0)
					{
						copiedNotes = [];
						copiedEvents = [];
						var pushedNotes:Array<Array<Dynamic>> = [];

						for (note in selectedNotes)
						{
							if(note == null) continue;

							var copied:Array<Dynamic> = makeNoteDataCopy(note.songData, note.isEvent);
							pushedNotes.push(copied);
							if(note.isEvent) copiedEvents.push(copied);
							else copiedNotes.push(copied);
						}
						pushedNotes.sort((a:Array<Dynamic>, b:Array<Dynamic>) -> FlxSort.byValues(FlxSort.ASCENDING, a[0], b[0]));
						
						var minTime:Float = pushedNotes[0][0];
						for (note in pushedNotes)
							note[0] -= minTime;
					}
				}
				else if(FlxG.keys.justPressed.V) // Paste (Ctrl + V)
				{
					if(copiedNotes.length > 0 || copiedEvents.length > 0)
					{
						selectionBox.visible = false;
						stopMovingNotes();
						resetSelectedNotes();
						selectedNotes = pasteCopiedNotesToSection();
						selectedNotes.sort(PlayState.sortByTime);

						var didFind:Bool = false;
						var minNoteData:Float = Math.POSITIVE_INFINITY;
						for (note in selectedNotes)
						{
							if(note == null || note.isEvent) continue;

							if(minNoteData > note.songData[1]) minNoteData = note.songData[1];
							didFind = true;
						}
						if(!didFind) minNoteData = 0;
						
						var pushedNotes:Array<MetaNote> = [];
						var pushedEvents:Array<EventMetaNote> = [];
						for (note in selectedNotes)
						{
							if(note == null) continue;

							if(!note.isEvent)
							{
								note.changeNoteData(Std.int(note.songData[1] - minNoteData));
								pushedNotes.push(note);
							}
							else pushedEvents.push(cast (note, EventMetaNote));
						}
						addUndoAction(ADD_NOTE, {notes: pushedNotes, events: pushedEvents});
						moveSelectedNotes(Std.int(minNoteData), selectedNotes[0].y);
					}
				}
				else if(FlxG.keys.justPressed.A) // Select All (Ctrl + A)
				{
					liveCur();
					var sel = selectedNotes;
					selectedNotes = curRenderedNotes.members.copy();
					addUndoAction(SELECT_NOTE, {old: sel, current: selectedNotes.copy()});
					onSelectNote();
					trace('Notes selected: ' + selectedNotes.length);
				}
				else if(FlxG.keys.justPressed.S) // Save (Ctrl + S)
					saveChart();
			}
			
			if(doCut || FlxG.keys.justPressed.DELETE || FlxG.keys.justPressed.BACKSPACE || (isMovingNotes && (FlxG.mouse.justPressedRight || FlxG.keys.justPressed.ESCAPE))) // Delete button
			{
				if(selectedNotes.length > 0)
				{
					var removedNotes:Array<MetaNote> = [];
					var removedEvents:Array<EventMetaNote> = [];
					var gone:haxe.ds.ObjectMap<MetaNote, Bool> = new haxe.ds.ObjectMap();
					for (note in selectedNotes)
					{
						if(note == null) continue;
						if(!note.isEvent)
						{
							gone.set(note, true);
							removedNotes.push(note);
						}
						else
						{
							var ev:EventMetaNote = cast (note, EventMetaNote);
							events.remove(ev);
							removedEvents.push(ev);
						}
					}
					dropNotes(gone);
					movingNotes.clear();
					isMovingNotes = false;
					selectedNotes = [];
					onSelectNote();
					softReloadNotes();
					addUndoAction(DELETE_NOTE, {notes: removedNotes, events: removedEvents});
				}
			}
			else if(canContinue)
			{
				if(FlxG.keys.justPressed.LEFT != FlxG.keys.justPressed.RIGHT) //Lower/Higher quant
				{
					if(FlxG.keys.justPressed.LEFT)
						curQuant = quantizations[Std.int(Math.max(quantizations.indexOf(curQuant) - 1, 0))];
					else
						curQuant = quantizations[Std.int(Math.min(quantizations.indexOf(curQuant) + 1, quantizations.length - 1))];
					forceDataUpdate = true;
				}
				else if(FlxG.keys.justPressed.Z != FlxG.keys.justPressed.X) //Decrease/Increase Zoom
				{
					if(FlxG.keys.justPressed.Z)
						curZoom = zoomList[Std.int(Math.max(zoomList.indexOf(curZoom) - 1, 0))];
					else
						curZoom = zoomList[Std.int(Math.min(zoomList.indexOf(curZoom) + 1, zoomList.length - 1))];
	
					notes.sort(byTime);
					var noteSec:Int = 0;
					var nextSectionTime:Float = cachedSectionTimes[noteSec + 1];
					var curSectionTime:Float = cachedSectionTimes[noteSec];
					for (num => note in notes)
					{
						if(note == null) continue;
			
						while(cachedSectionTimes[noteSec + 1] <= note.strumTime)
						{
							noteSec++;
							nextSectionTime = cachedSectionTimes[noteSec + 1];
							curSectionTime = cachedSectionTimes[noteSec];
						}
						positionNoteYOnTime(note, noteSec);
						note.updateSustainToZoom(cachedSectionCrochets[noteSec] / 4, curZoom);
					}
	
					for (event in events)
					{
						var secNum:Int = 0;
						for (time in cachedSectionTimes)
						{
							if(time > event.strumTime) break;
							secNum++;
						}
						positionNoteYOnTime(event, secNum);
					}
					loadSection();
					showOutput('Zoom: ${Math.round(curZoom * 100)}%');
					updateScrollY();
				}
			}
		}

		if(selectionBox.visible)
		{
			if(FlxG.mouse.releasedRight)
			{
				liveCur();
				var sel = selectedNotes.copy();
				updateSelectionBox();
				if(!FlxG.keys.pressed.SHIFT && !holdingAlt)
					resetSelectedNotes();

				var selectionBounds = selectionBox.getScreenBounds(null, camUI);
				for (note in curRenderedNotes)
				{
					if(note == null) continue;

					if(!selectedNotes.contains(note) || holdingAlt /*&& FlxG.overlap(selectionBox, note)*/) //overlap doesnt work here
					{
						var noteBounds = note.getScreenBounds(null, camUI);
						noteBounds.top -= scrollY;
						noteBounds.bottom -= scrollY;

						if(selectionBounds.overlaps(noteBounds))
						{
							if(holdingAlt && selectedNotes.contains(note))
							{
								selectedNotes.remove(note);
								if(note.loaded)
								{
									note.colorTransform.redMultiplier = note.colorTransform.greenMultiplier = note.colorTransform.blueMultiplier = 1;
									if(note.animation.curAnim != null) note.animation.curAnim.curFrame = 0;
								}
							}
							else selectedNotes.push(note);
							onSelectNote();
						}
					}
				}
				selectionBox.visible = false;
				addUndoAction(SELECT_NOTE, {old: sel, current: selectedNotes.copy()});
			}
			else if(FlxG.mouse.justMoved)
				updateSelectionBox();
		}
		else if(FlxG.mouse.pressedRight && (FlxG.mouse.deltaScreenX != 0 || FlxG.mouse.deltaScreenY != 0))
		{
			selectionBox.setPosition(FlxG.mouse.screenX, FlxG.mouse.screenY);
			selectionStart.set(FlxG.mouse.screenX, FlxG.mouse.screenY);
			selectionBox.visible = true;
			updateSelectionBox();
		}
		
		if(FlxG.mouse.justPressed && (FlxG.mouse.overlaps(mainBox.bg) || FlxG.mouse.overlaps(infoBox.bg) || (npsBox.visible && FlxG.mouse.overlaps(npsBox.bg)) || (lilBox.visible && FlxG.mouse.overlaps(lilBox.bg))
			|| (splitDropDown != null && (PsychUIInputText.focusOn == splitDropDown || FlxG.mouse.overlaps(splitDropDown, camUI)))))
			ignoreClickForThisFrame = true;

		var minX:Float = gridBg.x;
		if(SHOW_EVENT_COLUMN && lockedEvents) minX += GRID_SIZE;

		if(isMovingNotes && FlxG.mouse.justReleased)
			stopMovingNotes();

		if(FlxG.mouse.x >= minX && FlxG.mouse.x < gridBg.x + gridBg.width)
		{
			var diffX:Float = FlxG.mouse.x - gridBg.x;
			var diffY:Float = FlxG.mouse.y - gridBg.y;
			if(!FlxG.keys.pressed.SHIFT)
				diffY -= diffY % (GRID_SIZE / (curQuant/16));

			if(nextGridBg.visible) diffY = Math.min(diffY, gridBg.height + nextGridBg.height);
			else diffY = Math.min(diffY, gridBg.height);

			if(prevGridBg.visible) diffY = Math.max(diffY, -prevGridBg.height);
			else diffY = Math.max(diffY, 0);

			var noteData:Int = Math.floor(diffX / GRID_SIZE);
			dummyArrow.visible = !selectionBox.visible;
			dummyArrow.x = gridBg.x + noteData * GRID_SIZE;
			if(SHOW_EVENT_COLUMN)
				noteData--;

			if(FlxG.keys.pressed.SHIFT || FlxG.mouse.y >= gridBg.y || !prevGridBg.visible)
				dummyArrow.y = gridBg.y + diffY;
			else
			{
				var t:Float = (diffY - (GRID_SIZE / (curQuant/16)));
				if(FlxG.mouse.y >= gridBg.y) t *= curZoom;
				dummyArrow.y = gridBg.y + t;
			}

			if(isMovingNotes)
			{
				// Move note data
				var nData:Int = Std.int(Math.max(0, noteData));
				if(movingNotesLastData != nData)
				{
					var isFirst:Bool = true;
					var movingNotesMinData:Int = 0;
					var movingNotesMaxData:Int = 0;
					for (note in selectedNotes) //Find boundaries first
					{
						if(note == null || note.isEvent) continue;
	
						var data:Int = note.songData[1];
						if(isFirst || data < movingNotesMinData) movingNotesMinData = data;
						if(data > movingNotesMaxData) movingNotesMaxData = data;
						isFirst = false;
					}

					var diff:Int = nData - movingNotesLastData;
					var maxn:Int = (GRID_PLAYERS * GRID_COLUMNS_PER_PLAYER) - 1;
					movingNotesMinData += diff;
					movingNotesMaxData += diff;
					if(movingNotesMinData < 0)
						diff -= movingNotesMinData;
					else if(movingNotesMaxData > maxn)
						diff -= movingNotesMaxData - maxn;

					for (note in movingNotes)
					{
						if(note == null || note.isEvent) continue; //Events shouldn't change note data as they don't have one

						note.changeNoteData(note.songData[1] + diff);
						positionNoteXByData(note);
					}
				}
				movingNotesLastData = nData;

				// Move note strum time
				if(dummyArrow.y != movingNotesLastY)
				{
					var diff:Float = dummyArrow.y - movingNotesLastY;
					var curSecRow:Int = 0;
					for (note in movingNotes) //Try to figure out new strum time for the notes, DEFINITELY INACCURATE WITH BPM CHANGING, ALTHOUGH UNTESTED
					{
						if(note == null) continue;

						note.chartY += diff;
						var row:Float = (note.chartY / GRID_SIZE) * curZoom;
						while(curSecRow + 1 < cachedSectionRow.length && cachedSectionRow[curSecRow] <= row)
						{
							curSecRow++;
						}

						note.setStrumTime(Math.max(-5000, note.strumTime + (diff * cachedSectionCrochets[curSecRow] / 4) / GRID_SIZE * curZoom));
						positionNoteYOnTime(note, curSecRow);
						if(note.isEvent) cast (note, EventMetaNote).updateEventText();
					}
					movingNotesLastY = dummyArrow.y;
				}
			}
			else if(FlxG.mouse.justPressed && !ignoreClickForThisFrame)
			{
				if(FlxG.keys.pressed.CONTROL && FlxG.mouse.justPressed)
				{
					if(selectedNotes.length > 0)
						moveSelectedNotes(noteData, dummyArrow.y);
					else
						showOutput('You must select notes to move them!', true);
				}
				else if(FlxG.mouse.x >= gridBg.x && FlxG.mouse.x < gridBg.x + gridBg.width)
				{
					liveCur();
					// chartingstate porn aka fix to #19
					var cellTop:Float = (spamOn && !FlxG.keys.pressed.SHIFT && !holdingAlt) ? dummyArrow.y - 0.01 : Math.NEGATIVE_INFINITY;
					var closeNotes:Array<MetaNote> = curRenderedNotes.members.filter(function(note:MetaNote)
					{
						var chartY:Float = FlxG.mouse.y - note.chartY;
						return ((note.isEvent && noteData < 0) || (!note.isEvent && note.songData[1] == noteData)) && chartY >= 0 && chartY < GRID_SIZE && (note.isEvent || note.chartY >= cellTop);
					});
					closeNotes.sort(function(a:MetaNote, b:MetaNote) return Math.abs(a.strumTime - FlxG.mouse.y) < Math.abs(b.strumTime - FlxG.mouse.y) ? 1 : -1);

					var closest = closeNotes[0];
					if(closest != null && (!closest.isEvent || !lockedEvents))
					{
						if(FlxG.keys.pressed.SHIFT || holdingAlt) // Select Note/Event
						{
							var sel = selectedNotes.copy();
							if(!selectedNotes.contains(closest))
							{
								selectedNotes.push(closest);
								addUndoAction(SELECT_NOTE, {old: sel, current: selectedNotes.copy()});
							}
							else if(!holdingAlt)
							{
								resetSelectedNotes();
								selectedNotes.remove(closest);
								addUndoAction(SELECT_NOTE, {old: sel, current: selectedNotes.copy()});
							}
							trace('Notes selected: ' + selectedNotes.length);
						}
						else if(!FlxG.keys.pressed.CONTROL) // Remove Note/Event
						{
							var kind:String = !closest.isEvent ? 'note' : 'event';
							trace('Removed $kind at time: ${closest.strumTime}');
							if(!closest.isEvent)
								notes.remove(closest);
							else
								events.remove(cast (closest, EventMetaNote));

							selectedNotes.remove(closest);
							curRenderedNotes.remove(closest, true);
							addUndoAction(DELETE_NOTE, !closest.isEvent ? {notes: [closest]} : {events: [closest]});
						}
						if(selectedNotes.length == 1) onSelectNote();
						forceDataUpdate = true;
					}
					else if(!holdingAlt && FlxG.mouse.y >= gridBg.y && FlxG.mouse.y < gridBg.y + gridBg.height) // Add note
					{
						var strumTime:Float = (diffY / GRID_SIZE * Conductor.stepCrochet / curZoom) + cachedSectionTimes[curSec];
						if(noteData >= 0)
						{
							trace('Added note at time: $strumTime');
							var didAdd:Bool = false;

							var noteSetupData:Array<Dynamic> = [strumTime, noteData, 0];
							var typeSelected:String = noteTypes[noteTypeDropDown.selectedIndex].trim();
							if(typeSelected != null && typeSelected.length > 0)
								noteSetupData.push(typeSelected);

							var noteAdded:MetaNote = createNote(noteSetupData);
							for (num in sectionFirstNoteID...notes.length)
							{
								var note = notes[num];
								if(note.strumTime >= strumTime)
								{
									notes.insert(num, noteAdded);
									didAdd = true;
									break;
								}
							}
							if(!didAdd) notes.push(noteAdded);
							var spammed:Array<MetaNote> = spamOn ? spamExtras(noteSetupData) : [];

							if(!holdingAlt)
								resetSelectedNotes();

							selectedNotes.push(noteAdded);
							addUndoAction(ADD_NOTE, {notes: [noteAdded].concat(spammed)});
						}
						else if(!lockedEvents)
						{
							trace('Added event at time: $strumTime');
							var didAdd:Bool = false;

							var eventAdded:EventMetaNote = createEvent([strumTime, [[eventsList[Std.int(Math.max(eventDropDown.selectedIndex, 0))][0], value1InputText.text, value2InputText.text]]]);
							for (num in sectionFirstEventID...events.length)
							{
								var event = events[num];
								if(event.strumTime >= strumTime)
								{
									events.insert(num, eventAdded);
									didAdd = true;
									break;
								}
							}
							if(!didAdd) events.push(eventAdded);

							if(!holdingAlt)
								resetSelectedNotes();

							selectedNotes.push(eventAdded);
							addUndoAction(ADD_NOTE, {events: [eventAdded]});
						}
						onSelectNote();
						softReloadNotes();
					}
				}
			}
		}
		else if(!ignoreClickForThisFrame)
		{
			if(FlxG.mouse.justPressed)
				resetSelectedNotes();

			dummyArrow.visible = false;
		}
		ignoreClickForThisFrame = false;

		recountNotes(elapsed);
		var drawnNow:Int = noteDraw != null ? noteDraw.drawn : 0;
		statTimer += elapsed;
		if(Conductor.songPosition != lastTime || forceDataUpdate || drawnNow != lastDrawn || statTimer >= 0.5)
		{
			lastDrawn = drawnNow;
			statTimer = 0;
			var secEnd:Float = curSec + 1 < cachedSectionTimes.length ? cachedSectionTimes[curSec + 1] : Math.POSITIVE_INFINITY;
			var secNotes:Int = curSec < cachedSectionTimes.length ? firstNoteAt(secEnd) - firstNoteAt(cachedSectionTimes[curSec]) : 0;
			var curTime:String = FlxStringUtil.formatTime(Conductor.songPosition / 1000, true);
			var songLength:String = (FlxG.sound.music != null) ? FlxStringUtil.formatTime(FlxG.sound.music.length / 1000, true) : '???';
			var str:String =  '$curTime / $songLength' +
							  '\n\nSection: $curSec' +
							  '\nBeat: $curBeat' +
							  '\nStep: $curStep' +
							  '\n\nBeat Snap: ${curQuant} / 16' +
							  '\nSelected: ${selectedNotes.length}' +
							  '\n\nNotes: ${num(totalNotes())}' +
							  '\nBF: ${num(bfTotal())}' +
							  '\nOpp: ${num(totalNotes() - bfTotal())}' +
							  '\n\nRendered Notes: ${num(drawnNow)}' +
							  '\nSection Notes: ${num(secNotes)}' +
							  '\nFrame: ${CoolUtil.floorDecimal(frameMs, 1)}ms' +
							  '\nDraw: ${CoolUtil.floorDecimal(drawMs, 1)}ms, notes ${CoolUtil.floorDecimal(noteDraw != null ? noteDraw.ms : 0, 1)}ms';

			if(str != infoText.text)
			{
				infoText.text = str;
				if(infoText.autoSize) infoText.autoSize = false;
			}

			var vortexPlaying:Bool = (vortexEnabled && FlxG.sound.music != null && FlxG.sound.music.playing);
			var canPlayHitSound:Bool = (FlxG.sound.music != null && FlxG.sound.music.playing && lastTime < Conductor.songPosition);
			var hitSoundPlayer:Bool = (hitsoundPlayerStepper.value > 0);
			var hitSoundOpp:Bool = (hitsoundOpponentStepper.value > 0);
			var lilSing:Bool = lilChars.visible && FlxG.sound.music != null && FlxG.sound.music.playing && lastTime < Conductor.songPosition;
			// only notes we just scrolled past, walking the whole section dies on spam
			var tFrom:Float = Math.max(Math.min(lastTime, Conductor.songPosition), getMinNoteTime(curSec));
			var tTo:Float = Math.max(lastTime, Conductor.songPosition);
			var secEnd:Float = getMaxNoteTime(curSec);
			var ni:Int = firstNoteAt(tFrom);
			while(ni < notes.length)
			{
				var note:MetaNote = notes[ni++];
				if(note == null) continue;
				if(note.strumTime > tTo || note.strumTime >= secEnd) break;
				if(note.shown != reloadStamp) continue;

				note.alpha = (note.strumTime >= Conductor.songPosition) ? 1 : 0.6;
				if(Conductor.songPosition > note.strumTime && lastTime <= note.strumTime)
				{
					if(lilSing) lilChars.sing(note.mustPress, note.songData[1]);
					if(canPlayHitSound)
					{
						if(hitSoundPlayer && note.mustPress)
						{
							FlxG.sound.play(Paths.sound('hitsound'), hitsoundPlayerStepper.value);
							hitSoundPlayer = false;
						}
						else if(hitSoundOpp && !note.mustPress)
						{
							FlxG.sound.play(Paths.sound('hitsound'), hitsoundOpponentStepper.value);
							hitSoundOpp = false;
						}
					}

					if(vortexPlaying)
					{
						var strumNote:StrumNote = strumLineNotes.members[note.songData[1]];
						if(strumNote != null)
						{
							strumNote.playAnim('confirm', true);
							strumNote.resetAnim = Math.max(Conductor.stepCrochet * 1.25, note.sustainLength) / 1000 / playbackRate;
						}
					}
				}
			}

			// fat sections have no MetaNotes, hit them straight off the pack
			if(pack != null && (canPlayHitSound || vortexPlaying || lilSing))
			{
				var ps:NotePack.PackSec = pack.sorted(curSec);
				var pi:Int = ps != null ? ps.lower(tFrom) : 0;
				while(ps != null && pi < ps.t.length)
				{
					var t:Float = ps.at(pi);
					var lane:Int = ps.dAt(pi) & 0xFF;
					var len:Float = ps.lAt(pi);
					pi++;
					if(t > tTo || t >= secEnd) break;
					if(Conductor.songPosition <= t || lastTime > t) continue;

					var must:Bool = lane < GRID_COLUMNS_PER_PLAYER;
					if(lilSing) lilChars.sing(must, lane);
					if(canPlayHitSound)
					{
						if(hitSoundPlayer && must)
						{
							FlxG.sound.play(Paths.sound('hitsound'), hitsoundPlayerStepper.value);
							hitSoundPlayer = false;
						}
						else if(hitSoundOpp && !must)
						{
							FlxG.sound.play(Paths.sound('hitsound'), hitsoundOpponentStepper.value);
							hitSoundOpp = false;
						}
					}
					if(vortexPlaying)
					{
						var strumNote:StrumNote = strumLineNotes.members[lane];
						if(strumNote != null)
						{
							strumNote.playAnim('confirm', true);
							strumNote.resetAnim = Math.max(Conductor.stepCrochet * 1.25, len) / 1000 / playbackRate;
						}
					}
				}
			}
			forceDataUpdate = false;
			
			// moved from beatHit()
			if(metronomeStepper.value > 0 && lastBeatHit != curBeat)
				FlxG.sound.play(Paths.sound('Metronome_Tick'), metronomeStepper.value);

			lastBeatHit = curBeat;
		}

		if(selectedNotes.length > 0)
		{
			noteSelectionSine += elapsed;
			var sineValue:Float = 0.75 + Math.cos(Math.PI * noteSelectionSine * (isMovingNotes ? 8 : 2)) / 4;
			//trace(sineValue);

			var qPress = FlxG.keys.justPressed.Q;
			var ePress = FlxG.keys.justPressed.E;
			var addSus = (FlxG.keys.pressed.SHIFT ? 4 : 1) * (Conductor.stepCrochet / 2);
			if(qPress) addSus *= -1;

			if(qPress != ePress && selectedNotes.length != 1)
				susLengthStepper.value += addSus;

			var noteSec:Int = 0;
			for (note in selectedNotes)
			{
				if(note == null || !note.exists) continue;

				if(!note.isEvent)
				{
					if(qPress != ePress)
					{
						while(cachedSectionTimes.length > noteSec + 1 && cachedSectionTimes[noteSec + 1] <= note.strumTime)
							noteSec++;

						note.setSustainLength(note.sustainLength + addSus, cachedSectionCrochets[noteSec] / 4, curZoom);
						if(selectedNotes.length == 1)
							susLengthStepper.value = note.sustainLength;
					}
					if(note.loaded) note.animation.update(elapsed); //let selected notes be animated for better visibility
				}
				note.tint = sineValue;
				note.tintAt = MetaNote.frame;
				if(note.loaded) note.colorTransform.redMultiplier = note.colorTransform.greenMultiplier = note.colorTransform.blueMultiplier = sineValue;
			}
		}
		else noteSelectionSine = 0;

		outputTxt.alpha = outputAlpha;
		outputTxt.visible = (outputAlpha > 0);
		FlxG.camera.scroll.y = scrollY;
		lastFocus = PsychUIInputText.focusOn;
	}

	function moveSelectedNotes(noteData:Int = 0, lastY:Float) //This turns selected notes into moving notes
	{
		var originalNotes:Array<MetaNote> = [];
		var originalEvents:Array<EventMetaNote> = [];
		var movedNotes:Array<MetaNote> = [];
		var movedEvents:Array<EventMetaNote> = [];
		var gone:haxe.ds.ObjectMap<MetaNote, Bool> = new haxe.ds.ObjectMap();
		for (note in selectedNotes)
		{
			if(note == null) continue;

			if(!note.isEvent)
			{
				gone.set(note, true);
				var secNum:Int = 0;
				for (time in cachedSectionTimes)
				{
					if(time > note.strumTime) break;
					secNum++;
				}
				originalNotes.push(note);
				var mov:MetaNote = createNote(note.songData, secNum);
				fastAdd(movingNotes, mov);
				movedNotes.push(mov);
			}
			else
			{
				events.remove(cast (note, EventMetaNote));
				originalEvents.push(cast (note, EventMetaNote));
				var mov:EventMetaNote = createEvent(note.songData);
				fastAdd(movingNotes, mov);
				movedEvents.push(mov);
			}
		}
		dropNotes(gone);
		selectedNotes = movingNotes.members.copy();
		isMovingNotes = true;
		movingNotesLastY = lastY;
		movingNotesLastData = noteData;
		movingNotes.sort(cast PlayState.sortByTime);
		addUndoAction(MOVE_NOTE, {originalNotes: originalNotes, originalEvents: originalEvents, movedNotes: movedNotes, movedEvents: movedEvents});
		softReloadNotes();
	}

	function stopMovingNotes() //This turns moving notes into saved notes
	{
		var pushedNotes:Array<MetaNote> = [];
		var pushedEvents:Array<EventMetaNote> = [];
		var start:Int = notes.length;
		movingNotes.forEachAlive(function(note:MetaNote)
		{
			if(!note.isEvent)
			{
				notes.push(note);
				pushedNotes.push(note);
			}
			else
			{
				events.push(cast (note, EventMetaNote));
				pushedEvents.push(cast (note, EventMetaNote));
			}
		});
		sortTail(start);
		events.sort(PlayState.sortByTime);
		movingNotes.clear();
		isMovingNotes = false;
		softReloadNotes();
	}

	function makeNoteDataCopy(originalData:Array<Dynamic>, isEvent:Bool)
	{
		var dataCopy:Array<Dynamic> = originalData.copy();
		if(isEvent)
		{
			var eventGrp:Array<Array<Dynamic>> = cast dataCopy[1].copy();
			for (num => subEvent in eventGrp)
				eventGrp[num] = subEvent.copy();

			dataCopy[1] = eventGrp;
		}
		return dataCopy;
	}

	function updateScrollY()
	{
		var secStartTime:Null<Float> = cast cachedSectionTimes[curSec];
		var secCrochet:Null<Float> = cast cachedSectionCrochets[curSec];
		var secRows:Null<Float> = cast cachedSectionRow[curSec];
		if(secStartTime == null || secCrochet == null || secRows == null) return;

		scrollY = (((Conductor.songPosition - secStartTime) / secCrochet * GRID_SIZE * 4) + (secRows * GRID_SIZE)) * curZoom - FlxG.height/2;
	}

	function updateSelectionBox()
	{
		var diffX:Float = FlxG.mouse.screenX - selectionStart.x;
		var diffY:Float = FlxG.mouse.screenY - selectionStart.y;
		selectionBox.setPosition(selectionStart.x, selectionStart.y);

		if(diffX < 0) //Fixes negative X scale
		{
			diffX = Math.abs(diffX);
			selectionBox.x -= diffX;
		}
		if(diffY < 0) //Fixes negative Y scale
		{
			diffY = Math.abs(diffY);
			selectionBox.y -= diffY;
		}
		selectionBox.scale.set(diffX, diffY);
		selectionBox.updateHitbox();
	}

	function showOutput(message:String, isError:Bool = false)
	{
		trace(message);
		outputTxt.text = message;
		outputTxt.y = FlxG.height - outputTxt.height - 30;
		outputAlpha = 4;
		if(isError)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
			outputTxt.color = FlxColor.RED;
		}
		else
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			outputTxt.color = FlxColor.WHITE;
		}
	}

	var countedLen:Int = -1;
	var countTimer:Float = 0;
	var bfCount:Int = 0;
	var lastDrawn:Int = -1;
	var statTimer:Float = 0;

	// frame time readout in the info box, so we can actually see what's eating the fps on huge charts
	var drawMs:Float = 0;
	var frameMs:Float = 0;
	var lastFrame:Float = -1;
	override function draw()
	{
		var t0:Float = haxe.Timer.stamp();
		// flixel caps elapsed at 0.1 so it lies once things get really slow
		if(lastFrame >= 0) frameMs = (t0 - lastFrame) * 1000;
		lastFrame = t0;
		super.draw();
		drawMs = (haxe.Timer.stamp() - t0) * 1000;
	}
	var oppCount:Int = 0;
	var countPos:Int = 0;
	var countP:Int = 0;
	function recountNotes(elapsed:Float)
	{
		countTimer += elapsed;
		if(countPos == 0 && notes.length == countedLen && countTimer < 1) return;
		countTimer = 0;

		// a slice per frame so huge charts dont hitch
		var end:Int = Std.int(Math.min(notes.length, countPos + 200000));
		for (i in countPos...end)
		{
			var n:MetaNote = notes[i];
			if(n != null && n.mustPress) countP++;
		}
		countPos = end;
		if(countPos < notes.length) return;

		if(notes.length != countedLen || countP != bfCount) forceDataUpdate = true;
		countedLen = notes.length;
		bfCount = countP;
		oppCount = notes.length - countP;
		countPos = 0;
		countP = 0;
	}

	function resetSelectedNotes()
	{
		for (note in selectedNotes)
		{
			if(note == null || !note.exists || !note.loaded) continue;

			note.colorTransform.redMultiplier = note.colorTransform.greenMultiplier = note.colorTransform.blueMultiplier = 1;
			if(note.animation.curAnim != null) note.animation.curAnim.curFrame = 0;
		}
		selectedNotes = [];
		onSelectNote();
		forceDataUpdate = true;
	}

	function onSelectNote()
	{
		if(selectedNotes.length == 1) //Only one note selected
		{
			var note:MetaNote = selectedNotes[0];
			strumTimeStepper.value = note.strumTime;
			if(!note.isEvent) //Normal note
			{
				if(!note.isEvent)
				{
					susLengthLastVal = susLengthStepper.value = note.sustainLength;
					noteTypeDropDown.selectedIndex = Std.int(Math.max(0, noteTypes.indexOf(note.noteType)));
				}
				else
				{
					susLengthLastVal = susLengthStepper.value = 0;
					noteTypeDropDown.selectedLabel = '';
				}
			}
			else //Event note
			{
				var eventNote:EventMetaNote = cast (selectedNotes[0], EventMetaNote);
				updateSelectedEventText();
			}
		}
		else if(selectedNotes.length > 1)
		{
			susLengthStepper.min = -susLengthStepper.max;
			susLengthLastVal = susLengthStepper.value = 0;
			strumTimeStepper.value = selectedNotes[0].strumTime;
			noteTypeDropDown.selectedLabel = '';
			eventDropDown.selectedLabel = '';
			value1InputText.text = '';
			value2InputText.text = '';
		}
		forceDataUpdate = true;
	}

	function updateSelectedEventText()
	{
		if(selectedNotes.length == 1 && selectedNotes[0].isEvent)
		{
			var eventNote:EventMetaNote = cast (selectedNotes[0], EventMetaNote);
			curEventSelected = Std.int(FlxMath.bound(curEventSelected, 0, eventNote.events.length - 1));
			selectedEventText.text = 'Selected Event: ${curEventSelected + 1} / ${eventNote.events.length}';
			selectedEventText.visible = true;
			
			var myEvent:Array<String> = eventNote.events[curEventSelected];
			if(myEvent != null)
			{
				var eventName:String = (myEvent[0] != null) ? myEvent[0] : '';
				for (num => event in eventsList)
				{
					if(event[0] == eventName)
					{
						eventDropDown.selectedIndex = num;
						break;
					}
				}
				value1InputText.text = (myEvent[1] != null) ? myEvent[1] : '';
				value2InputText.text = (myEvent[2] != null) ? myEvent[2] : '';
			}
		}
		else selectedEventText.visible = false;
	}

	function createGrids()
	{
		var destroyed:Bool = false;
		var stripes:Array<Int> = null;
		if(prevGridBg != null)
		{
			stripes = prevGridBg.stripes;
			remove(prevGridBg);
			remove(gridBg);
			remove(nextGridBg);
			prevGridBg = FlxDestroyUtil.destroy(prevGridBg);
			gridBg = FlxDestroyUtil.destroy(gridBg);
			nextGridBg = FlxDestroyUtil.destroy(nextGridBg);
			destroyed = true;
		}

		var columnCount:Int = (GRID_COLUMNS_PER_PLAYER * GRID_PLAYERS) + (SHOW_EVENT_COLUMN ? 1 : 0);
		gridBg = new ChartingGridSprite(columnCount, gridColors[0], gridColors[1]);
		gridBg.x = 280; // old editor spot, boxes on the right

		prevGridBg = new ChartingGridSprite(columnCount, gridColorsOther[0], gridColorsOther[1]);
		nextGridBg = new ChartingGridSprite(columnCount, gridColorsOther[0], gridColorsOther[1]);
		prevGridBg.x = nextGridBg.x = gridBg.x;
		prevGridBg.stripes = nextGridBg.stripes = gridBg.stripes = stripes;
		
		if(destroyed)
		{
			insert(getFirstNull(), prevGridBg);
			insert(getFirstNull(), nextGridBg);
			insert(getFirstNull(), gridBg);
			loadSection();
		}
		else
		{
			add(prevGridBg);
			add(nextGridBg);
			add(gridBg);
		}
	}

	var cachedSectionRow:Array<Int>;
	var cachedSectionTimes:Array<Float>;
	var cachedSectionCrochets:Array<Float>;
	var cachedSectionBPMs:Array<Float>;
	function loadChart(song:SwagSong)
	{
		PlayState.SONG = song;
		pack = readPack;
		readPack = null;
		StageData.loadDirectory(PlayState.SONG);
		Conductor.bpm = PlayState.SONG.bpm;
	}

	function loadMusic(?killAudio:Bool = false)
	{
		setSongPlaying(false);
		var time:Float = Conductor.songPosition;

		if(killAudio)
		{
			var sndsToKill:Array<String> = [];
			for (key => snd in Paths.currentTrackedSounds)
			{
				//trace(key, snd);
				if(key.contains('/songs/${Paths.formatToSongPath(PlayState.SONG.song)}/') && snd != null)
				{
					sndsToKill.push(key);
					snd.close();
				}
			}

			for (key in sndsToKill)
			{
				Assets.cache.clear(key);
				Paths.currentTrackedSounds.remove(key);
				Paths.localTrackedAssets.remove(key);
			}
		}

		try
		{
			FlxG.sound.playMusic(Paths.inst(PlayState.SONG.song), 0);
			FlxG.sound.music.pause();
			FlxG.sound.music.time = time;
			FlxG.sound.music.onComplete = (function() songFinished = true);
		}
		catch(e:Exception)
		{
			FlxG.log.error('Error loading song: $e');
			return;
		}

		@:privateAccess vocals.cleanup(true);
		@:privateAccess opponentVocals.cleanup(true);
		if (PlayState.SONG.needsVoices)
		{
			try
			{
				var playerVocals:Sound = Paths.voices(PlayState.SONG.song, (characterData.vocalsP1 == null || characterData.vocalsP1.length < 1) ? 'Player' : characterData.vocalsP1);
				vocals.loadEmbedded(playerVocals != null ? playerVocals : Paths.voices(PlayState.SONG.song));
				vocals.volume = 0;
				vocals.play();
				vocals.pause();
				vocals.time = time;
				
				var oppVocals:Sound = Paths.voices(PlayState.SONG.song, (characterData.vocalsP2 == null || characterData.vocalsP2.length < 1) ? 'Opponent' : characterData.vocalsP2);
				if(oppVocals != null && oppVocals.length > 0)
				{
					opponentVocals.loadEmbedded(oppVocals);
					opponentVocals.volume = 0;
					opponentVocals.play();
					opponentVocals.pause();
					opponentVocals.time = time;
				}
			}
			catch (e:Dynamic) {}
		}

		#if DISCORD_ALLOWED
		DiscordClient.changePresence('Chart Editor', 'Song: ' + PlayState.SONG.song);
		#end

		updateAudioVolume();
		setPitch();
		_cacheSections();
	}

	function onSongComplete()
	{
		trace('song completed');
		setSongPlaying(false);
		Conductor.songPosition = FlxG.sound.music.time = vocals.time = opponentVocals.time = FlxG.sound.music.length - 1;
		curSec = PlayState.SONG.notes.length - 1;
		forceDataUpdate = true;
	}

	function updateAudioVolume()
	{
		FlxG.sound.music.volume = instVolumeStepper.value;
		vocals.volume = playerVolumeStepper.value;
		opponentVocals.volume = opponentVolumeStepper.value;
		if(instMuteCheckBox.checked) FlxG.sound.music.volume = 0;
		if(playerMuteCheckBox.checked) vocals.volume = 0;
		if(opponentMuteCheckBox.checked) opponentVocals.volume = 0;
	}

	var playbackRate:Float = 1;
	function setPitch(?value:Null<Float>)
	{
		#if FLX_PITCH
		if(value == null) value = playbackRate;
		FlxG.sound.music.pitch = value;
		vocals.pitch = value;
		opponentVocals.pitch = value;
		#end
	}

	function setSongPlaying(doPlay:Bool)
	{
		if(FlxG.sound.music == null) return;

		vocals.time = FlxG.sound.music.time;
		opponentVocals.time = FlxG.sound.music.time;

		if(doPlay)
		{
			FlxG.sound.music.play();
			if(FlxG.sound.music.time < vocals.length) vocals.play(true, FlxG.sound.music.time);
			if(FlxG.sound.music.time < opponentVocals.length) opponentVocals.play(true, FlxG.sound.music.time);
			updateAudioVolume();
		}
		else
		{
			FlxG.sound.music.pause();
			vocals.pause();
			opponentVocals.pause();
		}

		for (note in strumLineNotes)
		{
			note.alpha = doPlay ? 1 : 0.4;
			if(!doPlay)
			{
				note.playAnim('static');
				note.resetAnim = 0;
			}
		}
	}

	function reloadNotes()
	{
		selectedNotes = [];
		for (n in MetaNote.live) if(n != null) n.drop();
		for (event in events) if(event != null) event.destroy();
		notes = [];
		events = [];
		undoActions = [];
		MetaNote.live = [];
		behindRenderedNotes.clear();
		curRenderedNotes.clear();
		if(jobRunning) return; // still reading a chart, this gets called again later

		for (event in PlayState.SONG.events)
			if(event != null && (cachedSectionTimes.length < 1 || event[0] < cachedSectionTimes[cachedSectionTimes.length-1])) //dont spawn events over the time limit
				events.push(createEvent(event));
		events.sort(PlayState.sortByTime);

		MetaNote.prepTypeTexts(noteTypes.length);
		if(pack == null) pack = new NotePack(GRID_COLUMNS_PER_PLAYER);
		pack.absorb(PlayState.SONG);
		pack.setCols(GRID_COLUMNS_PER_PLAYER);
		// the ones that never fit in the pack are just real notes forever
		for (o in pack.odds)
			if(o.data != null && o.data.length > 1 && o.data[1] >= 0)
				notes.push(createNote(o.data, Std.int(FlxMath.bound(o.sec, 0, PlayState.SONG.notes.length - 1))));
		pack.odds = [];
		notes.sort(byTime);
		trace('Note count: ${num(totalNotes())}');
		loadSection();
		forceDataUpdate = true;
	}

	inline function totalNotes():Float
		return notes.length + (pack != null ? pack.count : 0);

	inline function bfTotal():Float
		return bfCount + (pack != null ? pack.bf() : 0);

	// sections around curSec become real notes, whatever scrolled away goes back in the pack
	function syncWindow()
	{
		if(pack == null || PlayState.SONG == null || PlayState.SONG.notes.length < 1 || cachedSectionTimes.length < 2) return;
		var last:Int = PlayState.SONG.notes.length - 1;
		// prev/next sections just get drawn off the pack now
		var lo:Int = Std.int(FlxMath.bound(curSec, 0, last));
		var hi:Int = lo;
		var from:Float = lo > 0 ? cachedSectionTimes[lo] : Math.NEGATIVE_INFINITY;
		var to:Float = hi < last ? cachedSectionTimes[hi + 1] : Math.POSITIVE_INFINITY;

		var keep:haxe.ds.ObjectMap<MetaNote, Bool> = null;
		if(selectedNotes.length > 0 || movingNotes.length > 0)
		{
			keep = new haxe.ds.ObjectMap();
			for (n in selectedNotes) if(n != null) keep.set(n, true);
			for(n in movingNotes) if(n != null) keep.set(n, true);
		}
		var k:Int = 0;
		var len:Int = notes.length;
		for (i in 0...len)
		{
			var n:MetaNote = notes[i];
			if(n == null) continue;
			if((n.strumTime < from || n.strumTime >= to) && (keep == null || !keep.exists(n)) && packNote(n))
			{
				n.drop();
				continue;
			}
			notes[k++] = n;
		}
		if(k < len) notes.resize(k);
		pack.rejoin();
		if(!isFlat(lo)) takeSecs(lo, hi);
	}

	// sections fatter than this stay in the pack until you actually touch them
	inline static var FLAT_AT:Int = 1000;
	function isFlat(s:Int):Bool
	{
		if(pack == null || s < 0 || s >= pack.secs.length) return false;
		var ps:NotePack.PackSec = pack.secs[s];
		return ps != null && ps.t.length > FLAT_AT;
	}

	// someone wants to click/select/edit the current section, make it real notes
	function liveCur()
	{
		if(pack == null || curSec < 0 || curSec >= pack.secs.length) return;
		var ps:NotePack.PackSec = pack.secs[curSec];
		if(ps == null || ps.t.length == 0) return;
		takeSecs(curSec, curSec);
		softReloadNotes(true);
	}

	inline function packNote(n:MetaNote):Bool
		return pack.put(secAt(n.strumTime), n.strumTime, Std.int(n.songData[1]), n.sustainLength, n.songData.length > 3 ? n.songData[3] : null);

	function takeSecs(a:Int, b:Int)
	{
		if(pack == null) return;
		a = Std.int(Math.max(0, a));
		b = Std.int(Math.min(PlayState.SONG.notes.length - 1, b));
		var got:Array<MetaNote> = [];
		for (s in a...b + 1)
		{
			var ps:NotePack.PackSec = pack.take(s);
			if(ps == null) continue;
			for (i in 0...ps.t.length)
			{
				var d:Int = ps.d[i];
				var data:Array<Dynamic> = [ps.t[i], d & 0xFF, ps.l[i]];
				var ty:String = pack.typeOf(d);
				if(ty != null) data.push(ty);
				got.push(createNote(data, s));
			}
		}
		if(got.length < 1) return;
		got.sort(byTime);
		var out:Array<MetaNote> = [];
		var i:Int = 0, j:Int = 0;
		while(i < notes.length && j < got.length) out.push(notes[i].strumTime <= got[j].strumTime ? notes[i++] : got[j++]);
		while(i < notes.length) out.push(notes[i++]);
		while(j < got.length) out.push(got[j++]);
		notes = out;
	}

	function checkInAll()
	{
		if(pack == null) pack = new NotePack(GRID_COLUMNS_PER_PLAYER);
		for (n in notes)
		{
			if(n == null) continue;
			if(!packNote(n)) pack.odds.push({sec: secAt(n.strumTime), data: n.songData.copy()});
			n.drop();
		}
		notes = [];
		pack.rejoin();
		pack.finish();
	}

	function packLoose()
	{
		if(pack == null) return;
		curRenderedNotes.clear();
		behindRenderedNotes.clear();
		var k:Int = 0;
		for(i in 0...notes.length)
		{
			var n:MetaNote = notes[i];
			if(n == null) continue;
			if(packNote(n)) n.drop();
			else notes[k++] = n;
		}
		notes.resize(k);
		pack.rejoin();
	}

	// last X sections copied forward, empty ones just share the notes so 2b note repeats dont eat the ram
	function repeatSections(back:Int, total:Int, swap:Bool, ?force:Array<Bool>, ?from:Int)
	{
		if(back < 1 || total < 1 || pack == null) return;
		var first:Int = from != null ? from : curSec;
		var end:Int = Std.int(Math.min(PlayState.SONG.notes.length - 1, first + total - 1));
		if(first - back < 0)
		{
			showOutput('Not enough sections behind this one!', true);
			return;
		}

		resetSelectedNotes();
		packLoose();
		var cols:Int = swap ? GRID_COLUMNS_PER_PLAYER : 0;
		var kept:Array<Dynamic> = [];
		var at:Int = first;
		runJob('Repeating sections', function()
		{
			while(at <= end)
			{
				var src:Int = at - back;
				var sec = PlayState.SONG.notes[at];
				var from = PlayState.SONG.notes[src];
				var ratio:Float = cachedSectionCrochets[at] / cachedSectionCrochets[src];
				if(!Math.isFinite(ratio) || ratio <= 0) ratio = 1;
				var old:NotePack.PackSec = pack.repeatSec(src, at, cachedSectionTimes[src], cachedSectionTimes[at], ratio, cols);
				kept.push({k: at, ps: old, must: sec.mustHitSection, gf: sec.gfSection, alt: sec.altAnim});
				sec.mustHitSection = force != null ? force[0] : from.mustHitSection;
				sec.gfSection = force != null ? force[1] : from.gfSection;
				sec.altAnim = from.altAnim;
				at++;
			}
			pack.finish();
		}, function()
		{
			addUndoAction(REPEAT_SECS, {secs: kept});
			forceDataUpdate = true;
			var msg:String = 'Copied into ${kept.length} sections';
			if(first + total - 1 > end) msg += ' (ran out of song)';
			showOutput(msg);
			loadSection();
		}, () -> end >= first ? (at - first) / (end - first + 1) : 1);
	}

	function deleteSections(a:Int, b:Int, bf:Bool, opp:Bool)
	{
		if(pack == null) return;
		a = Std.int(Math.max(0, a));
		b = Std.int(Math.min(PlayState.SONG.notes.length - 1, b));
		if(b < a) return;

		resetSelectedNotes();
		packLoose();
		var kept:Array<Dynamic> = [];
		var at:Int = a;
		runJob('Deleting sections', function()
		{
			while(at <= b)
			{
				var sec = PlayState.SONG.notes[at];
				kept.push({k: at, ps: pack.clearSec(at, bf, opp), must: sec.mustHitSection, gf: sec.gfSection, alt: sec.altAnim});
				at++;
			}
			pack.finish();
		}, function()
		{
			addUndoAction(DELETE_SECS, {secs: kept});
			forceDataUpdate = true;
			showOutput('Cleared sections $a to $b' + (bf != opp ? (bf ? ' (BF only)' : ' (opponent only)') : ''));
			loadSection();
		}, () -> (at - a) / (b - a + 1));
	}

	function curSecNotes():Array<MetaNote>
	{
		liveCur();
		var lo:Float = getMinNoteTime(curSec);
		var hi:Float = getMaxNoteTime(curSec);
		var out:Array<MetaNote> = [];
		var i:Int = firstNoteAt(lo);
		while(i < notes.length && notes[i].strumTime < hi)
		{
			var n:MetaNote = notes[i++];
			if(n != null && !n.isEvent && n.strumTime >= lo) out.push(n);
		}
		return out;
	}

	function clearSide(right:Bool)
	{
		var gone:haxe.ds.ObjectMap<MetaNote, Bool> = new haxe.ds.ObjectMap();
		var list:Array<MetaNote> = [];
		for (n in curSecNotes())
		{
			if((Std.int(n.songData[1]) >= GRID_COLUMNS_PER_PLAYER) != right) continue;
			gone.set(n, true);
			list.push(n);
			selectedNotes.remove(n);
		}
		if(list.length < 1) return;
		dropNotes(gone);
		addUndoAction(DELETE_NOTE, {notes: list});
		softReloadNotes(true);
	}

	// smallest snap every note sits on, so a flipped section stays on the grid
	function gridUnit(list:Array<MetaNote>, start:Float, crochet:Float):Float
	{
		var fits = function(t:Float, m:Int):Bool {
			var x:Float = (t - start) / crochet * m;
			return Math.abs(x - Math.fround(x)) < 0.05;
		};
		var d:Int = 1;
		for(n in list)
		{
			if(fits(n.strumTime, d)) continue;
			var ok:Bool = false;
			for (m in [1, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64, 96, 192])
			{
				if(!fits(n.strumTime, m)) continue;
				var x:Int = d, y:Int = m;
				while(y != 0)
				{
					var r:Int = x % y;
					x = y;
					y = r;
				}
				d = Std.int(d / x) * m;
				ok = 192 % d == 0;
				break;
			}
			if(!ok) return crochet / 192;
		}
		return crochet / d;
	}

	function flipSection()
	{
		var list:Array<MetaNote> = curSecNotes();
		var start:Float = cachedSectionTimes[curSec];
		var pivot:Float = start + cachedSectionTimes[curSec + 1] - gridUnit(list, start, cachedSectionCrochets[curSec]);
		remakeNotes(list, function(data, sec) {
			var hold:Float = data[2] != null && data[2] > 0 ? data[2] : 0;
			data[0] = Math.max(pivot - data[0] - hold, start);
			return true;
		}, 'flip');
	}

	function addJacks(amount:Int)
	{
		var list:Array<MetaNote> = curSecNotes();
		if(amount < 1 || list.length < 1)
		{
			showOutput('No notes to add jacks to!', true);
			return;
		}
		resetSelectedNotes();
		var gap:Float = cachedSectionCrochets[curSec] / 4;
		var end:Float = songEnd();
		var made:Array<MetaNote> = [];
		var start:Int = notes.length;
		for(n in list)
		{
			for(j in 1...amount + 1)
			{
				var data:Array<Dynamic> = makeNoteDataCopy(n.songData, false);
				data[0] = n.strumTime + gap * j;
				data[2] = 0;
				if(data[0] >= end) break;
				pushNoteData(data, made);
			}
		}
		sortTail(start);
		addUndoAction(ADD_NOTE, {notes: made});
		softReloadNotes();
		showOutput('Jacks: +${num(made.length)} notes');
	}

	// new lanes per side: no lane twice in a row, jacks stay jacks, holds keep their lane busy, duets stay duets
	function randomSection()
	{
		var list:Array<MetaNote> = curSecNotes();
		var kc:Int = GRID_COLUMNS_PER_PLAYER;
		if(list.length < 1 || kc < 2) return;

		var a:Array<MetaNote> = [];
		var b:Array<MetaNote> = [];
		for(n in list)
		{
			var l:Int = Std.int(n.songData[1]);
			if(l >= 0 && l < kc * 2) (l < kc ? a : b).push(n);
		}

		var res:haxe.ds.ObjectMap<MetaNote, Int> = new haxe.ds.ObjectMap();
		var first:Array<Int> = randomLanes(a, kc);
		for (k in 0...a.length) res.set(a[k], first[k]);

		var duet:Bool = a.length == b.length && b.length > 0;
		var k:Int = 0;
		while(duet && k < b.length)
		{
			if(Math.abs(a[k].strumTime - b[k].strumTime) > 0.001 || Std.int(a[k].songData[1]) != Std.int(b[k].songData[1]) - kc) duet = false;
			k++;
		}
		var second:Array<Int> = duet ? first : randomLanes(b, kc);
		for (k in 0...b.length) res.set(b[k], kc + second[k]);

		var i:Int = 0;
		remakeNotes(list, function(data, sec) {
			var l:Null<Int> = res.get(list[i++]);
			if(l != null) data[1] = l;
			return true;
		}, 'shuffle');
	}

	function randomLanes(side:Array<MetaNote>, kc:Int):Array<Int>
	{
		var len:Int = side.length;
		var out:Array<Int> = [for (_ in 0...len) -1];
		if(len == 0) return out;

		var orig:Array<Int> = [for (n in side) Std.int(n.songData[1]) % kc];
		var laneCur:Array<Int> = [for (_ in 0...kc) -5];
		var lanePrev:Array<Int> = [for (_ in 0...kc) -5];
		var origCur:Array<Int> = [for(_ in 0...kc) -5];
		var origPrev:Array<Int> = [for(_ in 0...kc) -5];
		var origLaneCur:Array<Int> = [for (_ in 0...kc) -1];
		var origLanePrev:Array<Int> = [for(_ in 0...kc) -1];
		var busy:Array<Float> = [for(_ in 0...kc) Math.NEGATIVE_INFINITY];
		var pool:Array<Int> = [];

		var chord:Int = 0;
		var prev:Int = -1;
		var a:Int = 0;
		while(a < len)
		{
			var ct:Float = side[a].strumTime;
			var b:Int = a + 1;
			while(b < len && side[b].strumTime - ct < 0.001) b++;
			chord++;

			// same lane as last chord = jack, keep it a jack
			for (k in a...b)
			{
				var o:Int = orig[k];
				if(prev < 0 || origPrev[o] != prev) continue;
				var lane:Int = origLanePrev[o];
				out[k] = lane;
				laneCur[lane] = chord;
				origCur[o] = chord;
				origLaneCur[o] = lane;
			}

			for (k in a...b)
			{
				if(out[k] >= 0) continue;
				var o:Int = orig[k];
				var lane:Int = origCur[o] == chord ? origLaneCur[o] : -1;

				var tries:Int = 0;
				while(lane < 0 && tries < 6)
				{
					var r:Int = FlxG.random.int(0, kc - 1);
					if(laneCur[r] != chord && lanePrev[r] != prev && busy[r] <= ct) lane = r;
					tries++;
				}

				if(lane < 0)
				{
					var best:Int = 1000000;
					pool.resize(0);
					for (l in 0...kc)
					{
						var c:Int = 0;
						if(laneCur[l] == chord) c += 10000;
						if(busy[l] > ct) c += 1000;
						if(lanePrev[l] == prev) c += 100;
						if(c < best)
						{
							best = c;
							pool.resize(0);
						}
						if(c == best) pool.push(l);
					}
					lane = pool[FlxG.random.int(0, pool.length - 1)];
				}

				out[k] = lane;
				laneCur[lane] = chord;
				origCur[o] = chord;
				origLaneCur[o] = lane;
			}

			for (k in a...b)
			{
				var sl:Float = side[k].sustainLength;
				if(sl >= 1 && ct + sl > busy[out[k]]) busy[out[k]] = ct + sl;
			}

			var tmp:Array<Int> = lanePrev;
			lanePrev = laneCur;
			laneCur = tmp;
			tmp = origPrev;
			origPrev = origCur;
			origCur = tmp;
			tmp = origLanePrev;
			origLanePrev = origLaneCur;
			origLaneCur = tmp;
			prev = chord;
			a = b;
		}
		return out;
	}

	function swapRepeat(data:Dynamic)
	{
		var kept:Array<Dynamic> = data.secs;
		if(kept == null || pack == null) return;
		resetSelectedNotes();
		packLoose();
		for (e in kept)
		{
			e.ps = pack.swapSec(e.k, e.ps);
			var sec = PlayState.SONG.notes[e.k];
			if(sec == null) continue;
			var must:Bool = sec.mustHitSection, gf:Bool = sec.gfSection, alt:Bool = sec.altAnim;
			sec.mustHitSection = e.must;
			sec.gfSection = e.gf;
			sec.altAnim = e.alt;
			e.must = must;
			e.gf = gf;
			e.alt = alt;
		}
		pack.recount();
		pack.finish();
		forceDataUpdate = true;
		loadSection();
	}

	function exportPack():NotePack
	{
		var p:NotePack = pack != null ? pack.lend() : new NotePack(GRID_COLUMNS_PER_PLAYER);
		for (n in notes)
		{
			if(n == null) continue;
			var s:Int = secAt(n.strumTime);
			if(!p.put(s, n.strumTime, Std.int(n.songData[1]), n.sustainLength, n.songData.length > 3 ? n.songData[3] : null))
				p.odds.push({sec: s, data: n.songData.copy()});
		}
		p.rejoin();
		p.finish();
		return p;
	}

	// the in-editor preview makes a Note for everything, so only for charts that can take it
	function previewNotes():Array<MetaNote>
	{
		if(totalNotes() > 2000000) return null;
		var all:Array<MetaNote> = notes.copy();
		previewExtra = [];
		if(pack != null)
		{
			for (s in 0...pack.secs.length)
			{
				var ps:NotePack.PackSec = pack.secs[s];
				if(ps == null || s >= PlayState.SONG.notes.length) continue;
				ps = ps.flat();
				for (i in 0...ps.t.length)
				{
					var d:Int = ps.d[i];
					var data:Array<Dynamic> = [ps.t[i], d & 0xFF, ps.l[i]];
					var ty:String = pack.typeOf(d);
					if(ty != null) data.push(ty);
					var n:MetaNote = createNote(data, s);
					all.push(n);
					previewExtra.push(n);
				}
			}
		}
		all.sort(byTime);
		return all;
	}

	function removeByValue(n:MetaNote)
	{
		var lane:Int = Std.int(n.songData[1]);
		var type:Dynamic = n.songData.length > 3 ? n.songData[3] : null;
		var i:Int = firstNoteAt(n.strumTime - 0.001);
		while(i < notes.length && notes[i].strumTime <= n.strumTime + 0.001)
		{
			var o:MetaNote = notes[i];
			if(Std.int(o.songData[1]) == lane && Math.abs(o.sustainLength - n.sustainLength) < 0.001 && (o.songData.length > 3 ? o.songData[3] : null) == type)
			{
				notes.splice(i, 1);
				o.drop();
				return;
			}
			i++;
		}
		if(pack != null) pack.removeValue(secAt(n.strumTime), n.strumTime, lane, n.sustainLength, type);
	}

	var jobRunning:Bool = false;
	var jobFinished:Bool = false;
	var jobFresh:Bool = false;
	var jobError:Dynamic = null;
	var jobLabel:String = '';
	var jobProgress:Void->Float = null;
	var jobDone:Void->Void = null;
	var jobBg:FlxSprite;
	var jobTxt:FlxText;

	function runJob(label:String, work:Void->Void, done:Void->Void, ?progress:Void->Float)
	{
		jobRunning = true;
		jobFinished = false;
		jobFresh = true;
		jobError = null;
		jobLabel = label;
		jobDone = done;
		jobProgress = progress;
		if(jobBg == null)
		{
			jobBg = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
			jobBg.scale.set(FlxG.width, FlxG.height);
			jobBg.updateHitbox();
			jobBg.alpha = 0.6;
			jobBg.cameras = [camUI];
			jobTxt = new FlxText(0, 0, FlxG.width, '', 24);
			jobTxt.setFormat(Paths.font('jetbrains.ttf'), 24, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
			jobTxt.borderSize = 2;
			jobTxt.cameras = [camUI];
		}
		jobBg.visible = jobTxt.visible = true;
		updateJobText();

		Thread.create(function()
		{
			// the gc kept re-marking millions of live notes the whole load, thats where all the time went lmao
			// everything made here stays alive anyway so just let it pile up till we're done
			#if cpp cpp.vm.Gc.enable(false); #end
			try work() catch(e:Dynamic) jobError = e;
			#if cpp cpp.vm.Gc.enable(true); #end
			jobFinished = true;
		});
	}

	function updateJobText()
	{
		var p:Float = jobProgress != null ? jobProgress() : -1;
		jobTxt.text = jobLabel + (p >= 0 ? ' ${Math.floor(p * 100)}%' : '...');
		jobTxt.screenCenter(Y);
	}

	function pollJob()
	{
		if(jobFresh)
		{
			remove(jobBg, true);
			remove(jobTxt, true);
			add(jobBg);
			add(jobTxt);
			jobFresh = false;
		}

		if(!jobFinished)
		{
			updateJobText();
			return;
		}

		jobRunning = false;
		MetaNote.offThread = false;
		jobBg.visible = jobTxt.visible = false;
		// gc was off the whole job, dump everything it left lying around before it eats all the ram
		#if cpp
		cpp.vm.Gc.run(true);
		cpp.vm.Gc.compact();
		#end
		var cb:Void->Void = jobDone;
		jobDone = null;
		jobProgress = null;
		if(jobError != null)
		{
			showOutput('Error: $jobError', true);
			trace(jobError);
			jobError = null;
			return;
		}
		if(cb != null) cb();
	}

	function readChartAsync(path:String, done:SwagSong->Void)
	{
		var parsed:SwagSong = null;
		var p:NotePack = new NotePack(GRID_COLUMNS_PER_PLAYER);
		var prog:Float = 0;
		runJob('Reading chart', function() {
			try parsed = PackCache.load(path, p, v -> prog = v) catch(e:Dynamic) {
				trace('editor cache didnt work out: $e');
				parsed = null;
			}
			if(parsed != null) return;
			p = new NotePack(GRID_COLUMNS_PER_PLAYER);
			prog = 0;

			var thr:Bool = notefield.chart.ThrChart.isThr(path);
			var root:Dynamic = thr
				? notefield.chart.ThrChart.editorPack(path, p, v -> prog = v)
				: notefield.chart.JsonChart.editorLoad(path, p, v -> prog = v);
			if(thr && root != null && Type.typeof(Reflect.field(root, 'song')) == TObject)
			{
				var inner:Dynamic = Reflect.field(root, 'song');
				var name:Dynamic = Reflect.field(inner, 'song');
				Reflect.setField(root, 'song', Std.isOfType(name, String) ? name : haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(notefield.chart.ThrChart.diskPath(path))));
			}
			var sub:Dynamic = root;
			if(root != null && Reflect.hasField(root, 'song') && Type.typeof(Reflect.field(root, 'song')) == TObject) sub = Reflect.field(root, 'song');
			if(!thr && sub != null && sub.notes != null && !Std.isOfType(sub.notes, Array))
			{
				// v-slice or something weird, old slow way
				p = new NotePack(GRID_COLUMNS_PER_PLAYER);
				parsed = Song.parseJSON(File.getContent(path), path);
				p.absorb(parsed);
			}
			else
			{
				parsed = p.adopt(root, path);
				if(p.count >= PackCache.MIN_NOTES)
				{
					jobLabel = 'Caching chart';
					prog = 0;
					PackCache.save(path, p, parsed, v -> prog = v);
				}
			}
		}, function() {
			readPack = parsed != null ? p : null;
			done(parsed);
		}, () -> prog);
	}

	function createNote(note:Dynamic, ?secNum:Null<Int> = null)
	{
		if(secNum == null) secNum = curSec;
		var section = PlayState.SONG.notes[secNum];

		var daStrumTime:Float = note[0];
		var daNoteData:Int = Std.int(note[1] % GRID_COLUMNS_PER_PLAYER);
		var gottaHitNote:Bool = (note[1] < GRID_COLUMNS_PER_PLAYER);

		var swagNote:MetaNote = new MetaNote(daStrumTime, daNoteData, note);
		swagNote.chartNoteData = Std.int(note[1]); // undo copies this back into songData, 0-3 only flipped opp notes to bf lmao
		swagNote.mustPress = gottaHitNote;
		swagNote.setSustainLength(note[2], cachedSectionCrochets[secNum] / 4, curZoom);
		swagNote.gfNote = (section.gfSection && gottaHitNote == section.mustHitSection);
		swagNote.noteType = note[3];
		var txt:FlxText = swagNote.findNoteTypeText(swagNote.noteType != null ? noteTypes.indexOf(swagNote.noteType) : 0);
		if(txt != null) txt.visible = showNoteTypeLabels;
		positionNoteXByData(swagNote);
		positionNoteYOnTime(swagNote, secNum);
		return swagNote;
	}

	function createEvent(event:Dynamic)
	{
		var daStrumTime:Float = event[0];
		var swagEvent:EventMetaNote = new EventMetaNote(daStrumTime, event);
		swagEvent.x = gridBg.x;
		swagEvent.eventText.x = swagEvent.x - swagEvent.eventText.width - 10;

		var secNum:Int = 0;
		for (i in 1...cachedSectionTimes.length)
		{
			if(cachedSectionTimes[i] > daStrumTime) break;
			secNum++;
		}
		positionNoteYOnTime(swagEvent, secNum);
		return swagEvent;
	}

	function _cacheSections()
	{
		var time:Float = 0;
		var row:Int = 0;
		cachedSectionRow = [];
		cachedSectionTimes = [];
		cachedSectionCrochets = [];
		cachedSectionBPMs = [];

		if(PlayState.SONG == null)
		{
			cachedSectionRow.push(0);
			cachedSectionTimes.push(0);
			cachedSectionCrochets.push(0);
			cachedSectionBPMs.push(0);
			return;
		}

		var bpm:Float = PlayState.SONG.bpm;
		var reachedLimit:Bool = false;
		for (secNum => section in PlayState.SONG.notes)
		{
			var secs:Null<Float> = cast section.sectionBeats;
			if(secs == null || Math.isNaN(secs) || secs <= 0) section.sectionBeats = 4;
	
			if(section.changeBPM) bpm = section.bpm;
			var beat:Float = Conductor.calculateCrochet(bpm);
			//trace(secBPM, beat);
			
			cachedSectionRow.push(row);
			cachedSectionTimes.push(time);
			cachedSectionCrochets.push(beat);
			cachedSectionBPMs.push(bpm);

			var lastTime:Float = time;
			var rowRound:Int = Math.round(4 * section.sectionBeats);
			row += rowRound;
			time += beat * (rowRound / 4);

			for (note in section.sectionNotes)
			{
				if(secNum > 0 && note[0] < lastTime) note[0] = lastTime;
				else if(secNum < PlayState.SONG.notes.length && note[0] >= time - 0.000001) note[0] = time - 0.000001;
			}
			if(pack != null && !adaptingTimes) pack.clamp(secNum, secNum > 0 ? lastTime : Math.NEGATIVE_INFINITY, time);

			if(FlxG.sound.music != null && time >= FlxG.sound.music.length)
			{
				var lastSectionNum:Int = PlayState.SONG.notes.length - 1;
				if(secNum < lastSectionNum) //Delete extra sections
				{
					while(PlayState.SONG.notes.length - 1 > secNum)
					{
						PlayState.SONG.notes.pop();
					}
	
					trace('breaking at section $secNum');
					if(pack != null) pack.truncate(PlayState.SONG.notes.length);
					reachedLimit = true;
					break;
				}
				else if(secNum == lastSectionNum)
				{
					trace('reached limit at section $secNum');
					reachedLimit = true;
				}
			}
		}

		if(FlxG.sound.music != null && !reachedLimit) //Created sections to fill blank space
		{
			var lastSection = PlayState.SONG.notes[PlayState.SONG.notes.length-1];
			var beat:Float = Conductor.calculateCrochet(bpm);
			var sectionBeats:Float = lastSection != null ? lastSection.sectionBeats : 4;
			var rowRound:Int = Math.round(4 * sectionBeats);
			var timeAdd:Float = beat * (rowRound / 4);
			var mustHitSec:Bool = lastSection != null ? lastSection.mustHitSection : true;
			var changeBpmSec:Bool = lastSection != null ? lastSection.changeBPM : false;
			var altAnimSec:Bool = lastSection != null ? lastSection.altAnim : false;
			var gfSec:Bool = lastSection != null ? lastSection.gfSection : false;

			while(!reachedLimit)
			{
				PlayState.SONG.notes.push({
					sectionNotes: [],
					sectionBeats: sectionBeats,
					mustHitSection: mustHitSec,
					bpm: bpm,
					changeBPM: changeBpmSec,
					altAnim: altAnimSec,
					gfSection: gfSec
				});

				cachedSectionRow.push(row);
				cachedSectionTimes.push(time);
				cachedSectionCrochets.push(beat);
				cachedSectionBPMs.push(bpm);

				row += rowRound;
				time += timeAdd;

				if(time >= FlxG.sound.music.length)
				{
					trace('created sections until ${PlayState.SONG.notes.length-1}');
					reachedLimit = true;
				}
			}
		}
		cachedSectionRow.push(row);
		cachedSectionTimes.push(time);
	}

	var showPreviousSection:Bool = true;
	var showNextSection:Bool = true;
	var showNoteTypeLabels:Bool = true;
	var forceDataUpdate:Bool = true;
	function loadSection(?sec:Null<Int> = null)
	{
		if(sec != null) curSec = sec;
		curSec = Std.int(FlxMath.bound(curSec, 0, PlayState.SONG.notes.length-1));
		Conductor.bpm = cachedSectionBPMs[curSec];

		var hei:Float = 0;
		if(curSec > 0)
		{
			prevGridBg.y = cachedSectionRow[curSec-1] * GRID_SIZE * curZoom;
			prevGridBg.rows = 4 * PlayState.SONG.notes[curSec-1].sectionBeats * curZoom;
			prevGridBg.visible = showPreviousSection;
			hei += prevGridBg.height;
			eventLockOverlay.y = prevGridBg.y;
		}
		else prevGridBg.visible = false;

		if(curSec < PlayState.SONG.notes.length - 1)
		{
			nextGridBg.y = cachedSectionRow[curSec+1] * GRID_SIZE * curZoom;
			nextGridBg.rows = 4 * PlayState.SONG.notes[curSec+1].sectionBeats * curZoom;
			nextGridBg.visible = showNextSection;
			hei += nextGridBg.height;
		}
		else nextGridBg.visible = false;

		gridBg.y = cachedSectionRow[curSec] * GRID_SIZE * curZoom;
		gridBg.rows = 4 * PlayState.SONG.notes[curSec].sectionBeats * curZoom;
		hei += gridBg.height;

		if(!prevGridBg.visible) eventLockOverlay.y = gridBg.y;
		eventLockOverlay.scale.y = hei;
		eventLockOverlay.updateHitbox();

		softReloadNotes();
		updateHeads();

		var sec = getCurChartSection();
		if(sec != null)
		{
			mustHitCheckBox.checked = sec.mustHitSection;
			gfSectionCheckBox.checked = sec.gfSection;
			altAnimSectionCheckBox.checked = sec.altAnim;
			changeBpmCheckBox.checked = sec.changeBPM;
			changeBpmStepper.value = Conductor.bpm;
			beatsPerSecStepper.value = sec.sectionBeats;

			strumTimeStepper.step = Conductor.stepCrochet;
			susLengthStepper.step = cachedSectionCrochets[curSec] / 4 / 2;
			susLengthStepper.max = susLengthStepper.step * 128;
			if(selectedNotes.length > 1) susLengthStepper.min = -susLengthStepper.max;
			else susLengthStepper.min = 0;
		}
		prevGridBg.vortexLineEnabled = gridBg.vortexLineEnabled = nextGridBg.vortexLineEnabled = vortexEnabled;
		prevGridBg.vortexLineSpace = gridBg.vortexLineSpace = nextGridBg.vortexLineSpace = GRID_SIZE * 4 * curZoom;
		updateWaveform();
	}

	var reloadStamp:Int = 0;
	function softReloadNotes(onlyCurrent:Bool = false)
	{
		if(!onlyCurrent) syncWindow();
		if(!onlyCurrent) behindRenderedNotes.clear();
		curRenderedNotes.clear();
		reloadStamp++;
		if(noteDraw != null) noteDraw.dirty = true;

		var minTime:Float = getMinNoteTime(curSec);
		var maxTime:Float = getMaxNoteTime(curSec);
		var crochet:Float = cachedSectionCrochets[curSec] / 4;

		// notes are sorted so just jump to the section
		sectionFirstNoteID = firstNoteAt(minTime);
		var i:Int = sectionFirstNoteID;
		while(i < notes.length)
		{
			var note:MetaNote = notes[i++];
			if(note == null) continue;
			if(note.strumTime >= maxTime) break;
			if(note.strumTime < minTime) continue;

			fastAdd(curRenderedNotes, note);
			note.shown = reloadStamp;
			note.alpha = (note.strumTime >= Conductor.songPosition) ? 1 : 0.6;
			if(note.hasSustain) note.updateSustainToZoom(crochet, curZoom);
		}

		sectionFirstEventID = 0;
		if(SHOW_EVENT_COLUMN)
		{
			var found:Bool = false;
			for (num => event in events)
			{
				if(event != null && event.strumTime >= minTime && event.strumTime < maxTime)
				{
					if(!found)
					{
						sectionFirstEventID = num;
						found = true;
					}
					fastAdd(curRenderedNotes, event);
					event.shown = reloadStamp;
					event.alpha = (event.strumTime >= Conductor.songPosition) ? 1 : 0.6;
					event.eventText.visible = true;
				}
			}
		}

		if(!onlyCurrent)
		{
			if(showPreviousSection && prevGridBg.visible) addBehind(getMinNoteTime(curSec-1), getMaxNoteTime(curSec-1));
			if(showNextSection && nextGridBg.visible) addBehind(getMinNoteTime(curSec+1), getMaxNoteTime(curSec+1));

			// bye bye offscreen sprites
			var keep:Map<MetaNote, Bool> = [];
			for (n in selectedNotes) if(n != null) keep.set(n, true);
			for(n in movingNotes) if(n != null) keep.set(n, true);
			var still:Array<MetaNote> = [];
			for (n in MetaNote.live)
			{
				if(n == null || !n.loaded) continue;
				if(n.shown == reloadStamp || keep.exists(n)) still.push(n);
				else n.drop();
			}
			MetaNote.live = still;
		}
	}

	function addBehind(from:Float, to:Float)
	{
		var crochet:Float = cachedSectionCrochets[curSec] / 4;
		var i:Int = firstNoteAt(from);
		while(i < notes.length)
		{
			var note:MetaNote = notes[i++];
			if(note == null) continue;
			if(note.strumTime >= to) break;
			if(note.strumTime < from) continue;

			fastAdd(behindRenderedNotes, note);
			note.shown = reloadStamp;
			note.alpha = 0.4;
			if(note.hasSustain) note.updateSustainToZoom(crochet, curZoom);
		}

		if(!SHOW_EVENT_COLUMN) return;
		for (event in events)
		{
			if(event == null || event.strumTime < from || event.strumTime >= to) continue;
			fastAdd(behindRenderedNotes, event);
			event.shown = reloadStamp;
			event.alpha = 0.4;
			event.eventText.visible = false;
		}
	}

	function firstNoteAt(t:Float):Int
	{
		var lo:Int = 0;
		var hi:Int = notes.length;
		while(lo < hi)
		{
			var mid:Int = (lo + hi) >> 1;
			var n:MetaNote = notes[mid];
			if(n != null && n.strumTime < t) lo = mid + 1;
			else hi = mid;
		}
		return lo;
	}

	// group.add does indexOf for dupes, big sections crawled because of it
	inline function fastAdd(g:FlxTypedGroup<MetaNote>, n:MetaNote)
	{
		g.members.push(n);
		@:privateAccess g.length++;
	}

	function dropNotes(gone:haxe.ds.ObjectMap<MetaNote, Bool>)
	{
		var k:Int = 0;
		var hit:haxe.ds.ObjectMap<MetaNote, Bool> = new haxe.ds.ObjectMap();
		for (n in notes)
		{
			if(!gone.exists(n)) notes[k++] = n;
			else hit.set(n, true);
		}
		if(k < notes.length) notes.resize(k);
		for(n in gone.keys()) if(n != null && !n.isEvent && !hit.exists(n)) removeByValue(n);
	}

	// only the new stuff gets sorted then merged, resorting a whole chart per click is dumb
	function sortTail(start:Int)
	{
		if(start >= notes.length) return;
		if(start <= 0)
		{
			notes.sort(byTime);
			return;
		}
		var tail:Array<MetaNote> = notes.slice(start);
		tail.sort(byTime);
		var t:Float = tail[0].strumTime;
		var a:Int = 0, b:Int = start;
		while(a < b)
		{
			var m:Int = (a + b) >> 1;
			if(notes[m].strumTime <= t) a = m + 1;
			else b = m;
		}
		var head:Array<MetaNote> = notes.slice(a, start);
		var i:Int = 0, j:Int = 0, k:Int = a;
		while(i < head.length && j < tail.length)
			notes[k++] = head[i].strumTime <= tail[j].strumTime ? head[i++] : tail[j++];
		while(i < head.length) notes[k++] = head[i++];
		while(j < tail.length) notes[k++] = tail[j++];
	}

	function getMinNoteTime(sec:Int)
	{
		var minTime:Float = Math.NEGATIVE_INFINITY;
		if(sec > 0)
			minTime = cachedSectionTimes[sec];
		return minTime;
	}

	function getMaxNoteTime(sec:Int)
	{
		var maxTime:Float = Math.POSITIVE_INFINITY;
		if(sec < cachedSectionTimes.length)
			maxTime = cachedSectionTimes[sec + 1];
		return maxTime;
	}

	function positionNoteXByData(note:MetaNote, ?data:Null<Int> = null)
	{
		if(data == null) data = note.songData[1];

		var noteX:Float = gridBg.x + (GRID_SIZE - note.width) / 2;
		if(SHOW_EVENT_COLUMN) noteX += GRID_SIZE;

		noteX += GRID_SIZE * data;
		note.x = noteX;
		//trace(gridBg.x, noteX);
	}

	function positionNoteYOnTime(note:MetaNote, section:Int)
	{
		var time:Float = note.strumTime - cachedSectionTimes[section];
		var noteY:Float = (time / cachedSectionCrochets[section]) * GRID_SIZE * 4 * curZoom;
		noteY += cachedSectionRow[section] * GRID_SIZE * curZoom;
		noteY = Math.max(noteY, -150);
		note.y = noteY + (GRID_SIZE/2 - note.height/2);
		note.chartY = noteY;
		//trace(gridBg.y, noteY);
	}

	var characterData:Dynamic = {};
	function updateJsonData():Void
	{
		for (i in 1...GRID_PLAYERS+1)
		{
			//trace('adding iconP$i');
			var data:CharacterFile = loadCharacterFile(Reflect.field(PlayState.SONG, 'player$i'));
			Reflect.setField(characterData, 'iconP$i', data != null && data.healthicon != null ? data.healthicon : 'face');
			Reflect.setField(characterData, 'vocalsP$i', data != null && data.vocals_file != null ? data.vocals_file : '');
		}
	}
	
	var _lastSec:Int = -1;
	var _lastGfSection:Null<Bool> = null;
	function updateHeads(ignoreCheck:Bool = false):Void
	{
		var curSecData:SwagSection = PlayState.SONG.notes[curSec];
		var isGfSection:Bool = (curSecData != null && curSecData.gfSection == true);
		if(_lastGfSection == isGfSection && _lastSec == curSec && !ignoreCheck) return; //optimization

		for (i in 0...GRID_PLAYERS)
		{
			var icon:HealthIcon = icons[i];
			//trace('changing iconP${icon.ID}');
			var iconName:String = Reflect.field(characterData, 'iconP${icon.ID}');
			icon.changeIcon(iconName);
		}

		if(icons.length > 1)
		{
			var iconP1:HealthIcon = icons[0];
			var iconP2:HealthIcon = icons[1];
			var mustHitSection:Bool = (curSecData != null && curSecData.mustHitSection == true);
			if (isGfSection)
			{
				if (mustHitSection)
					iconP1.changeIcon('gf');
				else
					iconP2.changeIcon('gf');
			}

			if(mustHitSection)
				mustHitIndicator.x = iconP1.x + iconP1.width/2;
			else
				mustHitIndicator.x = iconP2.x + iconP2.width/2;
		}
		_lastGfSection = isGfSection;
		_lastSec = curSec;
	}

	var playbackSlider:PsychUISlider;

	var mouseSnapCheckBox:PsychUICheckBox;
	var ignoreProgressCheckBox:PsychUICheckBox;
	var hitsoundPlayerStepper:PsychUINumericStepper;
	var hitsoundOpponentStepper:PsychUINumericStepper;
	var metronomeStepper:PsychUINumericStepper;

	var instVolumeStepper:PsychUINumericStepper;
	var instMuteCheckBox:PsychUICheckBox;
	var playerVolumeStepper:PsychUINumericStepper;
	var playerMuteCheckBox:PsychUICheckBox;
	var opponentVolumeStepper:PsychUINumericStepper;
	var opponentMuteCheckBox:PsychUICheckBox;
	function addChartingTab()
	{
		var tab_group = mainBox.getTab('Charting').menu;
		var objX = 10;
		var objY = 10;

		var txt = new FlxText(objX, objY, 280, "Any options here won't actually affect gameplay!");
		txt.alignment = CENTER;
		tab_group.add(txt);

		objY += 25;
		playbackSlider = new PsychUISlider(50, objY, function(v:Float) setPitch(playbackRate = v), 1, 0.1, 5.0, 200);
		playbackSlider.label = 'Playback Rate';
		
		objY += 60;
		mouseSnapCheckBox = new PsychUICheckBox(objX, objY, 'Mouse Scroll Snap', 100, function() chartEditorSave.data.mouseScrollSnap = mouseSnapCheckBox.checked);
		mouseSnapCheckBox.checked = chartEditorSave.data.mouseScrollSnap;

		ignoreProgressCheckBox = new PsychUICheckBox(objX + 150, objY, 'Ignore Progress Warnings', 100, function() chartEditorSave.data.ignoreProgressWarns = ignoreProgressCheckBox.checked);
		ignoreProgressCheckBox.checked = chartEditorSave.data.ignoreProgressWarns;

		objY += 50;
		hitsoundPlayerStepper = new PsychUINumericStepper(objX, objY, 0.2, 0, 0, 1, 1);
		hitsoundOpponentStepper = new PsychUINumericStepper(objX + 100, objY, 0.2, 0, 0, 1, 1);
		metronomeStepper = new PsychUINumericStepper(objX + 200, objY, 0.2, 0, 0, 1, 1);

		objY += 50;
		instVolumeStepper = new PsychUINumericStepper(objX, objY, 0.1, 0.6, 0, 1, 1);
		instVolumeStepper.onValueChange = updateAudioVolume;
		playerVolumeStepper = new PsychUINumericStepper(objX + 100, objY, 0.1, 1, 0, 1, 1);
		playerVolumeStepper.onValueChange = updateAudioVolume;
		opponentVolumeStepper = new PsychUINumericStepper(objX + 200, objY, 0.1, 1, 0, 1, 1);
		opponentVolumeStepper.onValueChange = updateAudioVolume;

		objY += 25;
		instMuteCheckBox = new PsychUICheckBox(objX, objY, 'Mute', 60, updateAudioVolume);
		playerMuteCheckBox = new PsychUICheckBox(objX + 100, objY, 'Mute', 60, updateAudioVolume);
		opponentMuteCheckBox = new PsychUICheckBox(objX + 200, objY, 'Mute', 60, updateAudioVolume);

		objY += 35;
		var graphCheck:PsychUICheckBox = null;
		graphCheck = new PsychUICheckBox(objX, objY, 'NPS Graph', 100, function() {
			npsBox.visible = graphCheck.checked;
			chartEditorSave.data.npsGraph = graphCheck.checked;
		});
		graphCheck.checked = chartEditorSave.data.npsGraph != false;
		tab_group.add(graphCheck);

		var lilCheck:PsychUICheckBox = null;
		lilCheck = new PsychUICheckBox(objX + 150, objY, 'Lil Chars', 100, function() {
			lilBox.visible = lilCheck.checked;
			chartEditorSave.data.lilChars = lilCheck.checked;
		});
		lilCheck.checked = chartEditorSave.data.lilChars != false;
		tab_group.add(lilCheck);

		tab_group.add(playbackSlider);
		tab_group.add(mouseSnapCheckBox);
		tab_group.add(ignoreProgressCheckBox);

		tab_group.add(new FlxText(hitsoundPlayerStepper.x, hitsoundPlayerStepper.y - 15, 100, 'Hitsound (Player):'));
		tab_group.add(new FlxText(hitsoundOpponentStepper.x, hitsoundOpponentStepper.y - 15, 100, 'Hitsound (Opp.):'));
		tab_group.add(new FlxText(metronomeStepper.x, metronomeStepper.y - 15, 100, 'Metronome:'));
		tab_group.add(hitsoundPlayerStepper);
		tab_group.add(hitsoundOpponentStepper);
		tab_group.add(metronomeStepper);
		
		tab_group.add(new FlxText(instVolumeStepper.x, instVolumeStepper.y - 15, 100, 'Inst. Volume:'));
		tab_group.add(new FlxText(playerVolumeStepper.x, playerVolumeStepper.y - 15, 100, 'Main Vocals:'));
		tab_group.add(new FlxText(opponentVolumeStepper.x, opponentVolumeStepper.y - 15, 100, 'Opp. Vocals:'));
		tab_group.add(instVolumeStepper);
		tab_group.add(instMuteCheckBox);
		tab_group.add(playerVolumeStepper);
		tab_group.add(playerMuteCheckBox);
		tab_group.add(opponentVolumeStepper);
		tab_group.add(opponentMuteCheckBox);
	}

	var gameOverCharDropDown:PsychUIDropDownMenu;
	var gameOverSndInputText:PsychUIInputText;
	var gameOverLoopInputText:PsychUIInputText;
	var gameOverRetryInputText:PsychUIInputText;
	var noRGBCheckBox:PsychUICheckBox;
	var noteTextureInputText:PsychUIInputText;
	var noteSplashesInputText:PsychUIInputText;
	function addDataTab()
	{
		var tab_group = mainBox.getTab('Data').menu;
		var objX = 10;
		var objY = 25;
		gameOverCharDropDown = new PsychUIDropDownMenu(objX, objY, [''], function(id:Int, character:String)
		{
			PlayState.SONG.gameOverChar = character;
			if(character.length < 1) Reflect.deleteField(PlayState.SONG, 'gameOverChar');
			trace('selected $character');
		});

		objY += 40;
		gameOverSndInputText = new PsychUIInputText(objX, objY, 120, '', 8);
		gameOverSndInputText.onChange = function(old:String, cur:String)
		{
			PlayState.SONG.gameOverSound = cur;
			if(cur.trim().length < 1) Reflect.deleteField(PlayState.SONG, 'gameOverSound');
		}
		objY += 40;
		gameOverLoopInputText = new PsychUIInputText(objX, objY, 120, '', 8);
		gameOverLoopInputText.onChange = function(old:String, cur:String)
		{
			PlayState.SONG.gameOverLoop = cur;
			if(cur.trim().length < 1) Reflect.deleteField(PlayState.SONG, 'gameOverLoop');
		}
		objY += 40;
		gameOverRetryInputText = new PsychUIInputText(objX, objY, 120, '', 8);
		gameOverRetryInputText.onChange = function(old:String, cur:String)
		{
			PlayState.SONG.gameOverEnd = cur;
			if(cur.trim().length < 1) Reflect.deleteField(PlayState.SONG, 'gameOverEnd');
		}

		objY += 35;
		noRGBCheckBox = new PsychUICheckBox(objX, objY, 'Disable Note RGB', 100, updateNotesRGB);
		
		objY += 40;
		noteTextureInputText = new PsychUIInputText(objX, objY, 120, '');
		noteTextureInputText.unfocus = function()
		{
			var changed:Bool = false;
			if(PlayState.SONG.arrowSkin != noteTextureInputText.text) changed = true;
			PlayState.SONG.arrowSkin = noteTextureInputText.text.trim();
			if(PlayState.SONG.arrowSkin.trim().length < 1) PlayState.SONG.arrowSkin = null;

			if(changed)
			{
				var textureLoad:String = 'images/${noteTextureInputText.text}.png';
				if(Paths.fileExists(textureLoad, IMAGE) || noteTextureInputText.text.trim() == '')
				{
					for (note in MetaNote.live)
						if(note != null && note.loaded && !note.isEvent) note.drop();
					if(noteTextureInputText.text.trim().length > 0) showOutput('Reloaded notes to: "$textureLoad"');
					else showOutput('Reloaded notes to default texture');
					
				}
				else showOutput('ERROR: "$textureLoad" not found.', true);
			}
		};

		noteSplashesInputText = new PsychUIInputText(objX + 140, objY, 120, '');
		noteSplashesInputText.onChange = function(old:String, cur:String)
		{
			PlayState.SONG.splashSkin = cur;
			if(cur.trim().length < 1) PlayState.SONG.splashSkin = null;
		}
	
		tab_group.add(new FlxText(gameOverCharDropDown.x, gameOverCharDropDown.y - 15, 120, 'Game Over Character:'));
		tab_group.add(new FlxText(gameOverSndInputText.x, gameOverSndInputText.y - 15, 180, 'Game Over Death Sound (sounds/):'));
		tab_group.add(new FlxText(gameOverLoopInputText.x, gameOverLoopInputText.y - 15, 180, 'Game Over Loop Music (music/):'));
		tab_group.add(new FlxText(gameOverRetryInputText.x, gameOverRetryInputText.y - 15, 180, 'Game Over Retry Music (music/):'));
		tab_group.add(gameOverSndInputText);
		tab_group.add(gameOverLoopInputText);
		tab_group.add(gameOverRetryInputText);
		tab_group.add(noRGBCheckBox);

		tab_group.add(new FlxText(noteTextureInputText.x, noteTextureInputText.y - 15, 100, 'Note Texture:'));
		tab_group.add(new FlxText(noteSplashesInputText.x, noteSplashesInputText.y - 15, 120, 'Note Splashes Texture:'));
		tab_group.add(noteTextureInputText);
		tab_group.add(noteSplashesInputText);

		tab_group.add(gameOverCharDropDown); //lowest priority to display properly
	}

	var eventDropDown:PsychUIDropDownMenu;
	var value1InputText:PsychUIInputText;
	var value2InputText:PsychUIInputText;
	var selectedEventText:FlxText;
	var eventDescriptionText:FlxText;

	var eventsList:Array<Array<String>>;
	var curEventSelected:Int = 0;
	function addEventsTab()
	{
		var tab_group = mainBox.getTab('Events').menu;
		var objX = 10;
		var objY = 25;

		eventDropDown = new PsychUIDropDownMenu(objX, objY, [], function(id:Int, character:String)
		{
			var eventSelected:Array<String> = eventsList[id];
			var eventName:String = eventSelected[0];
			var description:String = eventSelected[1];
			eventDescriptionText.text = description;
			if(selectedNotes.length > 1)
			{
				for (note in selectedNotes)
				{
					if(note == null || !note.isEvent) continue;

					var event:EventMetaNote = cast (note, EventMetaNote);
					event.events[event.events.length - 1][0] = eventName;
					event.updateEventText();
				}
			}
			else if(selectedNotes.length == 1 && selectedNotes[0].isEvent)
			{
				var event:EventMetaNote = cast (selectedNotes[0], EventMetaNote);
				event.events[Std.int(FlxMath.bound(curEventSelected, 0, event.events.length - 1))][0] = eventName;
				event.updateEventText();
			}
		});

		function genericEventButton(func:EventMetaNote->Void)
		{
			if(selectedNotes.length == 1)
			{
				if(selectedNotes[0].isEvent)
				{
					var event:EventMetaNote = cast (selectedNotes[0], EventMetaNote);
					func(event);
					updateSelectedEventText();
				}
				else showOutput('Note selected must be an Event!', true);
			}
			else showOutput('You must select a single event to press this button.', true);
		}

		var objX2 = 140;
		var removeButton:PsychUIButton = new PsychUIButton(objX2, objY, '-', function()
		{
			genericEventButton(function(event:EventMetaNote)
			{
				if(event.events.length > 1)
				{
					var selectedEvent = event.events[curEventSelected];
					if(selectedEvent != null)
					{
						event.events.remove(selectedEvent);
						event.updateEventText();
						curEventSelected--;
					}
					else showOutput('No event is selected when you deleted it?? Weird.', true);
				}
				else
				{
					selectedNotes.remove(event);
					events.remove(event);
					curRenderedNotes.remove(event, true);
					addUndoAction(DELETE_NOTE, {events: [event]});
				}
			});
		}, 20);
		var addButton:PsychUIButton = new PsychUIButton(objX2 + 30, objY, '+', function()
		{
			genericEventButton(function(event:EventMetaNote)
			{
				event.events.push([eventsList[Std.int(Math.max(eventDropDown.selectedIndex, 0))][0], value1InputText.text, value2InputText.text]);
				event.updateEventText();
				curEventSelected++;
			});
		}, 20);
		var leftButton:PsychUIButton = new PsychUIButton(objX2 + 80, objY, '<', function()
		{
			genericEventButton(function(event:EventMetaNote) curEventSelected = FlxMath.wrap(curEventSelected - 1, 0, event.events.length - 1));
		}, 20);
		var rightButton:PsychUIButton = new PsychUIButton(objX2 + 110, objY, '>', function()
		{
			genericEventButton(function(event:EventMetaNote) curEventSelected = FlxMath.wrap(curEventSelected + 1, 0, event.events.length - 1));
		}, 20);
		removeButton.normalStyle.bgColor = FlxColor.RED;
		removeButton.normalStyle.textColor = FlxColor.WHITE;
		addButton.normalStyle.bgColor = FlxColor.GREEN;
		addButton.normalStyle.textColor = FlxColor.WHITE;

		selectedEventText = new FlxText(150, objY + 30, 150, '');
		selectedEventText.visible = false;

		function changeEventsValue(str:String, n:Int)
		{
			if(selectedNotes.length > 1)
			{
				for (note in selectedNotes)
				{
					if(note == null || !note.isEvent) continue;

					var event:EventMetaNote = cast (note, EventMetaNote);
					event.events[event.events.length - 1][n] = str;
					event.updateEventText();
				}
			}
			else if(selectedNotes.length == 1 && selectedNotes[0].isEvent)
			{
				var event:EventMetaNote = cast (selectedNotes[0], EventMetaNote);
				event.events[Std.int(FlxMath.bound(curEventSelected, 0, event.events.length - 1))][n] = str;
				event.updateEventText();
			}
		}

		objY += 70;
		value1InputText = new PsychUIInputText(objX, objY, 120, '', 8);
		value1InputText.onChange = function(old:String, cur:String) changeEventsValue(cur, 1);
		value2InputText = new PsychUIInputText(objX + 150, objY, 120, '', 8);
		value2InputText.onChange = function(old:String, cur:String) changeEventsValue(cur, 2);

		objY += 40;
		eventDescriptionText = new FlxText(objX, objY, 280, defaultEvents[0][1]);

		tab_group.add(new FlxText(eventDropDown.x, eventDropDown.y - 15, 80, 'Event:'));
		tab_group.add(new FlxText(value1InputText.x, value1InputText.y - 15, 80, 'Value 1:'));
		tab_group.add(new FlxText(value2InputText.x, value2InputText.y - 15, 80, 'Value 2:'));

		tab_group.add(removeButton);
		tab_group.add(addButton);
		tab_group.add(leftButton);
		tab_group.add(rightButton);
		tab_group.add(selectedEventText);

		tab_group.add(value1InputText);
		tab_group.add(value2InputText);
		tab_group.add(eventDescriptionText);
		
		tab_group.add(eventDropDown); //lowest priority to display properly
	}

	var susLengthLastVal:Float = 0; //used for multiple notes selected
	var susLengthStepper:PsychUINumericStepper;
	var strumTimeStepper:PsychUINumericStepper;
	var noteTypeDropDown:PsychUIDropDownMenu;
	var noteTypes:Array<String>;
	function addNoteTab()
	{
		var tab_group = mainBox.getTab('Note').menu;
		var objX = 10;
		var objY = 25;

		susLengthStepper = new PsychUINumericStepper(objX, objY, Conductor.stepCrochet / 2, 0, 0, Conductor.stepCrochet * 128, 1, 80);
		susLengthStepper.onValueChange = function()
		{
			var halfStep:Float = (Conductor.stepCrochet / 2);
			trace(halfStep, susLengthStepper.value);
			var val:Float = Math.round(susLengthStepper.value / halfStep) * halfStep;
			susLengthStepper.value = val;
			if(susLengthLastVal != susLengthStepper.value)
			{
				if(selectedNotes.length > 1)
				{
					for (note in selectedNotes)
					{
						if(note == null && !note.isEvent) continue;
						note.setSustainLength(note.sustainLength + (susLengthStepper.value - susLengthLastVal), Conductor.stepCrochet, curZoom);
					}
				}
				else if(selectedNotes.length == 1) selectedNotes[0].setSustainLength(susLengthStepper.value, Conductor.stepCrochet, curZoom);
				susLengthLastVal = susLengthStepper.value;
			}
		};

		objY += 40;
		strumTimeStepper = new PsychUINumericStepper(objX, objY, Conductor.stepCrochet, 0, -5000, Math.POSITIVE_INFINITY, 3, 120);
		strumTimeStepper.onValueChange = function()
		{
			if(selectedNotes.length < 1) return;

			var firstTime:Float = selectedNotes[0].strumTime;
			for (note in selectedNotes)
			{
				if(note == null) continue;

				note.setStrumTime(Math.max(-5000, strumTimeStepper.value + (note.strumTime - firstTime)));
				positionNoteYOnTime(note, curSec);

				if(note.isEvent)
				{
					cast (note, EventMetaNote).updateEventText();
				}
			}
			softReloadNotes();
		};
		
		objY += 40;
		noteTypeDropDown = new PsychUIDropDownMenu(objX, objY, [], function(id:Int, changeToType:String)
		{
			var newSelected:Array<MetaNote> = [];
			var typeSelected:String = noteTypes[id].trim();
			for (note in selectedNotes)
			{
				if(note == null || note.isEvent) continue;

				if(typeSelected != null && typeSelected.length > 0)
					note.songData[3] = typeSelected;
				else
					note.songData.remove(note.songData[3]);

				var id:Int = notes.indexOf(note);
				if(id > -1)
				{
					notes[id] = createNote(note.songData, curSec);
					actionReplaceNotes(note, notes[id]);
					newSelected.push(notes[id]);
					note.destroy();
				}
			}
			selectedNotes = newSelected;
			softReloadNotes();
		}, 150);
		
		tab_group.add(new FlxText(susLengthStepper.x, susLengthStepper.y - 15, 80, 'Sustain length:'));
		tab_group.add(new FlxText(strumTimeStepper.x, strumTimeStepper.y - 15, 100, 'Note Hit time (ms):'));
		tab_group.add(new FlxText(noteTypeDropDown.x, noteTypeDropDown.y - 15, 80, 'Note Type:'));
		tab_group.add(susLengthStepper);
		tab_group.add(strumTimeStepper);
		tab_group.add(noteTypeDropDown);
	}

	var mustHitCheckBox:PsychUICheckBox;
	var gfSectionCheckBox:PsychUICheckBox;
	var altAnimSectionCheckBox:PsychUICheckBox;

	var changeBpmCheckBox:PsychUICheckBox;
	var changeBpmStepper:PsychUINumericStepper;
	var beatsPerSecStepper:PsychUINumericStepper;

	function addSectionTab()
	{
		var affectNotes:PsychUICheckBox = null;
		var affectEvents:PsychUICheckBox = null;
		var copyLastSecStepper:PsychUINumericStepper = null;
		var tab_group = mainBox.getTab('Section').menu;
		var objX = 10;
		var objY = 10;
		function copyNotesOnSection(?secOff:Int = 0, ?showMessage:Bool = true) //Used on "Copy Section" and "Copy Last Section" buttons
		{
			var curSectionTime:Null<Float> = cachedSectionTimes[curSec - secOff];
			if(curSectionTime == null)
			{
				//showOutput('ERROR: Unknown section??', true);
				return;
			}

			var nextSectionTime:Null<Float> = cachedSectionTimes[curSec - secOff + 1];
			if(nextSectionTime == null) Math.POSITIVE_INFINITY;

			var notesCopyNum:Int = 0;
			if(affectNotes.checked)
			{
				takeSecs(curSec - secOff, curSec - secOff);
				copiedNotes = [];
				for (note in notes)
				{
					if(note.strumTime >= curSectionTime && note.strumTime < nextSectionTime)
					{
						var dataCopy:Array<Dynamic> = makeNoteDataCopy(note.songData, false);
						dataCopy[0] = note.strumTime - curSectionTime;
						copiedNotes.push(dataCopy);
						notesCopyNum++;
					}
				}
			}

			var eventsCopyNum:Int = 0;
			if(affectEvents.checked)
			{
				copiedEvents = [];
				for (event in events)
				{
					if(event.strumTime >= curSectionTime && event.strumTime < nextSectionTime)
					{
						var dataCopy:Array<Dynamic> = makeNoteDataCopy(event.songData, true);
						dataCopy[0] = event.strumTime - curSectionTime;
						copiedEvents.push(dataCopy);
						eventsCopyNum++;
					}
				}
			}

			if(showMessage)
			{
				if(notesCopyNum == 0 && eventsCopyNum == 0)
				{
					showOutput('Nothing to copy!', true);
					return;
				}

				var str:String = '';
				if(notesCopyNum > 0) str += 'Notes Copied: $notesCopyNum';
				if(eventsCopyNum > 0)
				{
					if(str.length > 0) str += '\n';
					str += 'Events Copied: $eventsCopyNum';
				}
	
				if(str.length > 0) showOutput(str);
			}
		}

		mustHitCheckBox = new PsychUICheckBox(objX, objY, 'Must Hit Sec.', 70, function()
		{
			var sec = getCurChartSection();
			if(sec != null) sec.mustHitSection = mustHitCheckBox.checked;
			updateHeads(true);
		});
		gfSectionCheckBox = new PsychUICheckBox(objX + 100, objY, 'GF Section', 70, function()
		{
			var sec = getCurChartSection();
			if(sec != null) sec.gfSection = gfSectionCheckBox.checked;
			updateHeads(true);
		});
		altAnimSectionCheckBox = new PsychUICheckBox(objX + 200, objY, 'Alt Anim', 70, function()
		{
			var sec = getCurChartSection();
			if(sec != null) sec.altAnim = altAnimSectionCheckBox.checked;
		});

		objY += 40;
		changeBpmCheckBox = new PsychUICheckBox(objX, objY, 'Change BPM', 80, function()
		{
			var sec = getCurChartSection();
			if(sec != null)
			{
				var oldTimes:Array<Float> = cachedSectionTimes.copy();
				sec.changeBPM = changeBpmCheckBox.checked;
				if(!Reflect.hasField(sec, 'bpm')) sec.bpm = changeBpmStepper.value;
				adaptNotesToNewTimes(oldTimes);
			}
		});

		objY += 25;
		changeBpmStepper = new PsychUINumericStepper(objX, objY, 1, 0, 1, Math.POSITIVE_INFINITY, 3);
		changeBpmStepper.onValueChange = function()
		{
			var sec = getCurChartSection();
			if(sec != null)
			{
				var oldTimes:Array<Float> = cachedSectionTimes.copy();
				sec.bpm = changeBpmStepper.value;
				sec.changeBPM = true;
				changeBpmCheckBox.checked = true;
				adaptNotesToNewTimes(oldTimes);
			}
		};

		beatsPerSecStepper = new PsychUINumericStepper(objX + 150, objY, 1, 4, 1, 16, 2);
		beatsPerSecStepper.onValueChange = function()
		{
			beatsPerSecStepper.value = Math.round(beatsPerSecStepper.value * 4) / 4;
			var sec = getCurChartSection();
			if(sec != null)
			{
				var oldTimes:Array<Float> = cachedSectionTimes.copy();
				sec.sectionBeats = beatsPerSecStepper.value;
				adaptNotesToNewTimes(oldTimes);
			}
		};

		objY += 40;
		var copyButton:PsychUIButton = new PsychUIButton(objX, objY, 'Copy Section', copyNotesOnSection.bind());
		var pasteButton:PsychUIButton = new PsychUIButton(objX + 100, objY, 'Paste Section', function()
		{
			pasteCopiedNotesToSection(affectNotes.checked, affectEvents.checked);
		});
		var clearButton:PsychUIButton = new PsychUIButton(objX + 200, objY, 'Clear', function()
		{
			liveCur();
			var gone:haxe.ds.ObjectMap<MetaNote, Bool> = new haxe.ds.ObjectMap();
			for (note in curRenderedNotes)
			{
				if(note == null) continue;

				if(!note.isEvent && affectNotes.checked)
					gone.set(note, true);
				if(note.isEvent && affectEvents.checked)
					events.remove(cast (note, EventMetaNote));

				selectedNotes.remove(note);
			}
			dropNotes(gone);
			softReloadNotes(true);
		});
		clearButton.normalStyle.bgColor = FlxColor.RED;
		clearButton.normalStyle.textColor = FlxColor.WHITE;

		objY += 25;
		affectNotes = new PsychUICheckBox(objX, objY, 'Notes', 60);
		affectNotes.checked = true;
		affectEvents = new PsychUICheckBox(objX + 100, objY, 'Events', 60);

		objY += 32;
		var copyLastSecButton:PsychUIButton = new PsychUIButton(objX, objY, 'Copy Last Section', function()
		{
			var lastCopiedNotes = copiedNotes;
			var lastCopiedEvents = copiedEvents;
			copyNotesOnSection(Std.int(copyLastSecStepper.value), false);
			pasteCopiedNotesToSection(affectNotes.checked, affectEvents.checked);
			copiedNotes = lastCopiedNotes;
			copiedEvents = lastCopiedEvents;
		});
		copyLastSecButton.resize(80, 26);
		copyLastSecStepper = new PsychUINumericStepper(objX + 110, objY + 2, 1, 1, -999, 999, 0);
		
		objY += 40;
		var swapSectionButton:PsychUIButton = new PsychUIButton(objX, objY, 'Swap Section', function()
		{
			liveCur();
			var maxData:Int = GRID_COLUMNS_PER_PLAYER * GRID_PLAYERS;
			for (note in curRenderedNotes)
			{
				if(note != null && !note.isEvent)
				{
					var data:Int = note.songData[1] + GRID_COLUMNS_PER_PLAYER;
					if(data >= maxData) data -= maxData;
					note.changeNoteData(data);
					positionNoteXByData(note);
				}
			}
			softReloadNotes(true);
		});
		var duetSectionButton:PsychUIButton = new PsychUIButton(objX + 100, objY, 'Duet Section', function()
		{
			liveCur();
			var side:Int = -1;
			for (note in curRenderedNotes.members)
			{
				if(note == null || note.isEvent) continue;

				//First figure out if there are notes on more than one player's sides to cancel operation early
				if(side > -1)
				{
					if(Math.floor(note.songData[1] / GRID_COLUMNS_PER_PLAYER) != side)
					{
						showOutput('You cannot press this button with notes on more than one side.');
						return;
					}
				}
				else side = Math.floor(note.songData[1] / GRID_COLUMNS_PER_PLAYER);
			}

			var pushedNotes:Array<MetaNote> = [];
			for (note in curRenderedNotes.members)
			{
				if(note == null || note.isEvent) continue;

				for (i in 0...GRID_PLAYERS)
				{
					if(i == side) continue;

					var songDataCopy:Array<Dynamic> = note.songData.copy();
					songDataCopy[1] = note.noteData + i * GRID_COLUMNS_PER_PLAYER;
					var newNote = createNote(songDataCopy);
					notes.push(newNote);
					pushedNotes.push(newNote);
				}
			}
			notes.sort(byTime);
			softReloadNotes(true);
			
			addUndoAction(ADD_NOTE, {notes: pushedNotes});
		});
		var mirrorNotesButton:PsychUIButton = new PsychUIButton(objX + 200, objY, 'Mirror Notes', function()
		{
			liveCur();
			var maxData:Int = GRID_COLUMNS_PER_PLAYER * GRID_PLAYERS;
			for (note in curRenderedNotes)
			{
				if(note == null || note.isEvent) continue;

				var data:Int = Std.int(note.songData[1]);
				note.changeNoteData((Math.floor(data / GRID_COLUMNS_PER_PLAYER) * GRID_COLUMNS_PER_PLAYER) + GRID_COLUMNS_PER_PLAYER - note.noteData - 1);
				positionNoteXByData(note);
			}
			softReloadNotes(true);
		});

		objY += 50;
		var repeatLast:PsychUINumericStepper = new PsychUINumericStepper(objX, objY, 1, 1, 1, 9999, 0, 45);
		var repeatNext:PsychUINumericStepper = new PsychUINumericStepper(objX + 80, objY, 1, 1, 1, 9999, 0, 45);
		var repeatTimes:PsychUINumericStepper = new PsychUINumericStepper(objX + 160, objY, 1, 1, 1, 99999, 0, 45);
		objY += 25;
		var repeatButton:PsychUIButton = new PsychUIButton(objX, objY, 'Repeat Sections', function()
		{
			repeatSections(Std.int(repeatLast.value), Std.int(repeatNext.value) * Std.int(repeatTimes.value), FlxG.keys.pressed.CONTROL, repeatKeep ? null : [repeatMust, repeatGf]);
		});
		repeatButton.resize(100, 20);
		var repeatHint:FlxText = new FlxText(objX + 110, objY + 3, 180, '(hold Ctrl to swap sides)');

		// what the copies get for must hit / gf, alt anim always comes from the copied section
		objY += 25;
		var keepFlags:PsychUICheckBox = null;
		var forceMust:PsychUICheckBox = null;
		var forceGf:PsychUICheckBox = null;
		keepFlags = new PsychUICheckBox(objX, objY, 'Keep Sec. Flags', 80, function()
		{
			repeatKeep = keepFlags.checked;
			if(repeatKeep) forceMust.checked = forceGf.checked = repeatMust = repeatGf = false;
		});
		forceMust = new PsychUICheckBox(objX + 100, objY, 'All Must Hit', 70, function()
		{
			repeatMust = forceMust.checked;
			if(repeatMust) keepFlags.checked = repeatKeep = false;
		});
		forceGf = new PsychUICheckBox(objX + 200, objY, 'All GF', 60, function()
		{
			repeatGf = forceGf.checked;
			if(repeatGf) keepFlags.checked = repeatKeep = false;
		});
		keepFlags.checked = repeatKeep;
		forceMust.checked = !repeatKeep && repeatMust;
		forceGf.checked = !repeatKeep && repeatGf;

		tab_group.add(new FlxText(repeatLast.x, repeatLast.y - 15, 80, 'Last:'));
		tab_group.add(new FlxText(repeatNext.x, repeatNext.y - 15, 80, 'Into Next:'));
		tab_group.add(new FlxText(repeatTimes.x, repeatTimes.y - 15, 80, 'Times:'));
		tab_group.add(repeatLast);
		tab_group.add(repeatNext);
		tab_group.add(repeatTimes);
		tab_group.add(repeatButton);
		tab_group.add(repeatHint);
		tab_group.add(keepFlags);
		tab_group.add(forceMust);
		tab_group.add(forceGf);

		objY += 30;
		var flipButton:PsychUIButton = new PsychUIButton(objX, objY, 'Flip Section', flipSection);
		var clearLeftButton:PsychUIButton = new PsychUIButton(objX + 100, objY, 'Clear Left', () -> clearSide(false));
		var clearRightButton:PsychUIButton = new PsychUIButton(objX + 200, objY, 'Clear Right', () -> clearSide(true));
		for (b in [clearLeftButton, clearRightButton])
		{
			b.normalStyle.bgColor = FlxColor.RED;
			b.normalStyle.textColor = FlxColor.WHITE;
		}

		objY += 25;
		var randomButton:PsychUIButton = new PsychUIButton(objX, objY, 'Random', randomSection);
		randomButton.normalStyle.bgColor = 0xFF7A3FB0;
		randomButton.normalStyle.textColor = FlxColor.WHITE;
		var jacksStepper:PsychUINumericStepper = new PsychUINumericStepper(objX + 100, objY, 1, 1, 1, 16384, 0);
		var jacksButton:PsychUIButton = new PsychUIButton(objX + 200, objY, 'Add Jacks', () -> addJacks(Std.int(jacksStepper.value)));

		objY += 25;
		var copyNextStepper:PsychUINumericStepper = new PsychUINumericStepper(objX + 100, objY, 1, 1, 1, 9999, 0);
		var copyNextButton:PsychUIButton = new PsychUIButton(objX + 200, objY, 'Copy Into Next', function()
		{
			repeatSections(1, Std.int(copyNextStepper.value), FlxG.keys.pressed.CONTROL, null, curSec + 1);
		});
		var copyNextText:FlxText = new FlxText(objX, objY + 3, 100, 'Copy this into');

		objY += 25;
		var delFrom:PsychUINumericStepper = new PsychUINumericStepper(objX + 42, objY, 1, 0, 0, 999999, 0, 45);
		var delTo:PsychUINumericStepper = new PsychUINumericStepper(objX + 140, objY, 1, 0, 0, 999999, 0, 45);
		var delButton:PsychUIButton = new PsychUIButton(objX + 222, objY, 'Delete', function()
		{
			var bf:Bool = FlxG.keys.pressed.SHIFT, opp:Bool = FlxG.keys.pressed.CONTROL;
			if(!bf && !opp) bf = opp = true;
			var a:Int = Std.int(delFrom.value), b:Int = Std.int(delTo.value);
			var go:Void->Void = () -> deleteSections(a, b, bf, opp);
			if(!ignoreProgressCheckBox.checked) openSubState(new Prompt('Delete the notes in sections $a to $b?', go));
			else go();
		});
		delButton.resize(68, 20);
		delButton.normalStyle.bgColor = FlxColor.RED;
		delButton.normalStyle.textColor = FlxColor.WHITE;

		tab_group.add(flipButton);
		tab_group.add(clearLeftButton);
		tab_group.add(clearRightButton);
		tab_group.add(randomButton);
		tab_group.add(jacksStepper);
		tab_group.add(jacksButton);
		tab_group.add(copyNextText);
		tab_group.add(copyNextStepper);
		tab_group.add(copyNextButton);
		tab_group.add(new FlxText(objX, objY + 3, 40, 'Delete'));
		tab_group.add(delFrom);
		tab_group.add(new FlxText(objX + 124, objY + 3, 20, 'to'));
		tab_group.add(delTo);
		tab_group.add(delButton);

		tab_group.add(mustHitCheckBox);
		tab_group.add(gfSectionCheckBox);
		tab_group.add(altAnimSectionCheckBox);

		tab_group.add(new FlxText(beatsPerSecStepper.x, beatsPerSecStepper.y - 15, 100, 'Beats per Section:'));
		tab_group.add(changeBpmCheckBox);
		tab_group.add(changeBpmStepper);
		tab_group.add(beatsPerSecStepper);
		
		tab_group.add(copyButton);
		tab_group.add(pasteButton);
		tab_group.add(clearButton);
		tab_group.add(affectNotes);
		tab_group.add(affectEvents);

		tab_group.add(copyLastSecButton);
		tab_group.add(copyLastSecStepper);

		tab_group.add(swapSectionButton);
		tab_group.add(duetSectionButton);
		tab_group.add(mirrorNotesButton);
	}

	function reloadNotesDropdowns()
	{
		// Event drop down
		if(eventDropDown != null)
		{
			eventsList = [];
			var eventFiles:Array<String> = loadFileList('custom_events/', ['.txt']);
			for (file in eventFiles)
			{
				var desc:String = Paths.getTextFromFile('custom_events/$file.txt');
				eventsList.push([file, desc]);
			}

			for (id => event in defaultEvents)
				if(!eventsList.contains(event))
					eventsList.insert(id, event);
			
			var displayEventsList:Array<String> = [];
			for (id => data in eventsList)
			{
				if(id > 0)
					displayEventsList[id] = '$id. ${data[0]}';
				else
					displayEventsList.push('');
			}

			var lastSelected:String = eventDropDown.selectedLabel;
			eventDropDown.list = displayEventsList;
			eventDropDown.selectedLabel = lastSelected;
		}

		// Note type drop down
		if(noteTypeDropDown != null)
		{
			var exts:Array<String> = ['.txt'];
			#if LUA_ALLOWED exts.push('.lua'); #end
			#if HSCRIPT_ALLOWED exts.push('.hx'); #end
			noteTypes = loadFileList('custom_notetypes/', exts);
			for (id => noteType in Note.defaultNoteTypes)
				if(!noteTypes.contains(noteType))
					noteTypes.insert(id, noteType);

			if(Song.chartPath != null && Song.chartPath.length > 0)
			{
				var parentFolder:String = Song.chartPath.replace('\\', '/');
				parentFolder = parentFolder.substr(0, Song.chartPath.lastIndexOf('/')+1);
				var notetypeFile:Array<String> = CoolUtil.coolTextFile(parentFolder + 'notetypes.txt');
				if(notetypeFile.length > 0)
				{
					for (ntTyp in notetypeFile)
					{
						var name:String = ntTyp.trim();
						if(!noteTypes.contains(name))
							noteTypes.push(name);
					}
				}
			}
			
			var displayNoteTypes:Array<String> = noteTypes.copy();
			for (id => key in displayNoteTypes)
			{
				if(id == 0) continue;
				displayNoteTypes[id] = '$id. $key';
			}
			
			var lastSelected:String = noteTypeDropDown.selectedLabel;
			noteTypeDropDown.list = displayNoteTypes;
			noteTypeDropDown.selectedLabel = lastSelected;
		}
	}

	function pasteCopiedNotesToSection(?canCopyNotes:Bool = true, ?canCopyEvents:Bool = true, ?showMessage:Bool = true) //Used on "Paste Section" and "Copy Last Section" buttons
	{
		var curSectionTime:Null<Float> = cachedSectionTimes[curSec];
		if(curSectionTime == null)
		{
			showOutput('ERROR: Unknown section??', true);
			return [];
		}

		var pushedNotes:Array<MetaNote> = [];
		var nts:Array<MetaNote> = [];
		var evs:Array<EventMetaNote> = [];
		if(canCopyNotes && copiedNotes.length > 0)
		{
			for (note in copiedNotes)
			{
				if(note == null) continue;
				var dataCopy:Array<Dynamic> = makeNoteDataCopy(note, false);
				dataCopy[0] += curSectionTime;

				var createdNote = createNote(dataCopy, curSec);
				notes.push(createdNote);
				pushedNotes.push(createdNote);
				nts.push(createdNote);
			}
			notes.sort(byTime);
		}

		if(canCopyEvents && copiedEvents.length > 0)
		{
			for (event in copiedEvents)
			{
				if(event == null) continue;
				var dataCopy:Array<Dynamic> = makeNoteDataCopy(event, true);
				dataCopy[0] += curSectionTime;

				var createdEvent = createEvent(dataCopy);
				events.push(createdEvent);
				pushedNotes.push(createdEvent);
				evs.push(createdEvent);
			}
			events.sort(PlayState.sortByTime);
		}
		loadSection();
		
		if(showMessage)
		{
			if(nts.length == 0 && evs.length == 0)
			{
				showOutput('Nothing to paste!', true);
				return [];
			}

			var str:String = '';
			if(nts.length > 0) str += 'Notes Added: ${nts.length}';
			if(evs.length > 0)
			{
				if(str.length > 0) str += '\n';
				str += 'Events Added: ${evs.length}';
			}

			if(str.length > 0) showOutput(str);
		}
		addUndoAction(ADD_NOTE, {notes: nts, events: evs});
		return pushedNotes;
	}

	// spam tab from the old editor
	var spamOn:Bool = false;
	var spamCap:Bool = false;
	var spamCountStepper:PsychUINumericStepper;
	var spamMultStepper:PsychUINumericStepper;
	var spamSideStepper:PsychUINumericStepper;
	var spamRangeCheck:PsychUICheckBox;
	var spamFromStepper:PsychUINumericStepper;
	var spamToStepper:PsychUINumericStepper;
	var shiftStepsStepper:PsychUINumericStepper;
	var dupeStepper:PsychUINumericStepper;
	var spamInfo:FlxText;
	var spamInfoKey:String = null;
	var spamPages:Array<Array<FlxSprite>> = [[], []];
	var spamPageBtns:Array<PsychUIButton> = [];
	static var spamPage:Int = 0;

	static var echoSource:Int = 0;
	static var echoLanes:Int = 0;
	static var echoSide:Int = 0;
	static var echoHolds:Int = 0;
	static var echoSnap:Bool = false;
	static var echoSkip:Bool = true;
	static var ECHO_SOURCES:Array<String> = ['This section', 'Step range'];
	static var ECHO_LANES:Array<String> = ['Same', 'Mirror', 'Mirror Alternate', 'Shift'];
	static var ECHO_SIDES:Array<String> = ['Same', 'Swap', 'Alternate'];
	static var ECHO_HOLDS:Array<String> = ['Scale with ratio', 'Keep length', 'Turn into taps'];
	var echoFromStepper:PsychUINumericStepper;
	var echoToStepper:PsychUINumericStepper;
	var echoCountStepper:PsychUINumericStepper;
	var echoRatioStepper:PsychUINumericStepper;
	var echoGapStepper:PsychUINumericStepper;
	var echoLengthStepper:PsychUINumericStepper;
	var echoShiftStepper:PsychUINumericStepper;
	var echoInfo:FlxText;
	var echoInfoKey:String = null;

	function addSpamTab()
	{
		var tab_group = mainBox.getTab('Spam').menu;
		var top:Float = 28;
		var page:Array<FlxSprite> = null;
		function put(obj:FlxSprite)
		{
			tab_group.add(obj);
			page.push(obj);
			return obj;
		}
		function label(x:Float, y:Float, txt:String, ?wid:Int = 0, ?dim:Bool = false)
		{
			var t:FlxText = new FlxText(x, y, wid, txt);
			if(dim) t.alpha = 0.7;
			put(t);
			return t;
		}
		function header(x:Float, y:Float, txt:String)
		{
			var t:FlxText = label(x, y, txt.toUpperCase());
			t.color = 0xFFFFD84A;
			return t;
		}
		function btn(x:Float, y:Float, txt:String, wid:Int, cb:Void->Void, ?col:Null<FlxColor> = null)
		{
			var b:PsychUIButton = new PsychUIButton(x, y, txt, cb, wid);
			if(col != null)
			{
				b.normalStyle = {bgColor: col, textColor: FlxColor.WHITE, bgAlpha: 1};
				b.bg.color = col;
				b.text.color = FlxColor.WHITE;
			}
			put(b);
			return b;
		}
		function stepper(x:Float, y:Float, step:Float, val:Float, min:Float, max:Float, dec:Int, ?wid:Int = 60)
		{
			var s:PsychUINumericStepper = new PsychUINumericStepper(x, y, step, val, min, max, dec, wid);
			put(s);
			return s;
		}
		function double(s:PsychUINumericStepper, x:Float, y:Float)
		{
			btn(x, y, 'x2', 30, () -> s.value = Math.min(s.max, s.value * 2), 0xFF2E8B57);
			btn(x + 34, y, '/2', 30, () -> s.value = Math.max(s.min, s.value / 2), 0xFFB03A3A);
		}

		for(i in 0...2)
		{
			var pg:Int = i;
			var b:PsychUIButton = new PsychUIButton(pg == 0 ? 10 : 152, 4, pg == 0 ? 'Spam Tools' : 'Echo', () -> setSpamPage(pg), 138);
			tab_group.add(b);
			spamPageBtns.push(b);
		}

		page = spamPages[0];
		header(10, top, 'EZ Spam (Placing)');
		var check:PsychUICheckBox = null;
		check = new PsychUICheckBox(10, top + 14, 'Enabled', 60, () -> spamOn = check.checked);
		check.checked = spamOn;
		put(check);

		label(10, top + 40, 'Count');
		spamCountStepper = stepper(75, top + 38, 1, 1, 0, 999999, 4, 70);
		double(spamCountStepper, 160, top + 37);
		label(10, top + 64, 'Multiplier');
		spamMultStepper = stepper(75, top + 62, 1, 1, 0.001, 999999, 4, 70);
		double(spamMultStepper, 160, top + 61);
		label(10, top + 88, 'Sideways');
		spamSideStepper = stepper(75, top + 86, 1, 0, -999, 999, 0, 50);
		label(140, top + 88, 'lanes', 0, true);
		var capCheck:PsychUICheckBox = null;
		capCheck = new PsychUICheckBox(185, top + 84, 'Cap to Side', 70, () -> spamCap = capCheck.checked);
		capCheck.checked = spamCap;
		put(capCheck);
		label(10, top + 108, 'One click places Count x Multiplier notes, 1 / Multiplier steps apart.', 280, true);

		header(10, top + 136, 'Section Notes');
		label(10, top + 154, 'Sections');
		spamFromStepper = stepper(75, top + 152, 1, 0, 0, 999999, 0, 50);
		label(139, top + 154, 'to', 0, true);
		spamToStepper = stepper(153, top + 152, 1, 0, 0, 999999, 0, 50);
		spamRangeCheck = new PsychUICheckBox(222, top + 150, 'Range', 40, function()
		{
			if(spamRangeCheck.checked && spamFromStepper.value == 0 && spamToStepper.value == 0)
				spamFromStepper.value = spamToStepper.value = curSec;
		});
		put(spamRangeCheck);

		label(10, top + 178, 'Stretch');
		var stretchStepper = stepper(75, top + 176, 0.25, 1, 0.001, 8192, 3, 70);
		double(stretchStepper, 160, top + 175);
		btn(230, top + 175, 'Stretch', 60, () -> stretchNotes(stretchStepper.value));

		label(10, top + 202, 'Shift V.');
		shiftStepsStepper = stepper(75, top + 200, 1, 1, -8192, 8192, 3, 70);
		double(shiftStepsStepper, 160, top + 199);
		btn(230, top + 199, 'Shift', 60, () -> shiftNotes(shiftStepsStepper.value));

		label(10, top + 226, 'Shift H.');
		var lanesStepper = stepper(75, top + 224, 1, 1, -999, 999, 0, 70);
		double(lanesStepper, 160, top + 223);
		btn(230, top + 223, 'Shift', 60, () -> shiftLanes(Math.floor(lanesStepper.value)));

		label(10, top + 250, 'Duplicate');
		dupeStepper = stepper(75, top + 248, 1, 1, 1, 1024, 0, 70);
		double(dupeStepper, 160, top + 247);
		btn(230, top + 247, 'Duplicate', 60, () -> duplicateNotes(Std.int(dupeStepper.value), shiftStepsStepper.value));

		label(10, top + 274, 'Stacked');
		var stackStepper = stepper(75, top + 272, 0.5, 0, 0, 100000, 3, 70);
		label(150, top + 274, 'ms apart', 0, true);
		btn(230, top + 271, 'Remove', 60, () -> removeStacked(stackStepper.value), 0xFFB03A3A);

		spamInfo = label(10, top + 298, '', 280, true);

		page = spamPages[1];
		header(10, top, 'Echo');
		label(10, top + 20, 'Source');
		label(10, top + 46, 'From');
		echoFromStepper = stepper(75, top + 44, 1, 0, 0, 99999, 3);
		label(150, top + 46, 'To');
		echoToStepper = stepper(175, top + 44, 1, 16, 0, 99999, 3);
		label(250, top + 46, 'steps', 0, true);

		label(10, top + 70, 'Echoes');
		echoCountStepper = stepper(75, top + 68, 1, 2, 1, 2147483647, 0, 70);
		double(echoCountStepper, 160, top + 67);
		label(10, top + 94, 'Ratio');
		echoRatioStepper = stepper(75, top + 92, 0.05, 0.5, 0.05, 4, 3, 70);
		double(echoRatioStepper, 160, top + 91);
		label(10, top + 118, 'Gap');
		echoGapStepper = stepper(75, top + 116, 1, 0, 0, 9999, 3);
		label(150, top + 118, 'Length');
		echoLengthStepper = stepper(195, top + 116, 1, 0, 0, 99999, 3);

		label(10, top + 142, 'Lanes');
		label(190, top + 142, 'by');
		echoShiftStepper = stepper(210, top + 140, 1, 1, -999, 999, 0, 50);
		label(10, top + 166, 'Side');
		label(10, top + 190, 'Holds');

		var echoCap:PsychUICheckBox = null;
		echoCap = new PsychUICheckBox(10, top + 212, 'Cap to Side', 80, function()
		{
			spamCap = echoCap.checked;
			capCheck.checked = spamCap;
		});
		echoCap.checked = spamCap;
		put(echoCap);
		capCheck.onClick = () -> echoCap.checked = spamCap = capCheck.checked;
		var snapCheck:PsychUICheckBox = null;
		snapCheck = new PsychUICheckBox(152, top + 212, 'Snap to Grid', 80, () -> echoSnap = snapCheck.checked);
		snapCheck.checked = echoSnap;
		put(snapCheck);
		var skipCheck:PsychUICheckBox = null;
		skipCheck = new PsychUICheckBox(10, top + 234, 'Skip notes already there', 160, () -> echoSkip = skipCheck.checked);
		skipCheck.checked = echoSkip;
		put(skipCheck);

		btn(10, top + 258, 'Echo', 280, echoPattern, 0xFFC8962D);
		echoInfo = label(10, top + 284, '', 280, true);

		// dropdowns last so they sit on top
		function drop(y:Float, wid:Int, list:Array<String>, sel:Int, pick:Int->Void, ?x:Float = 75)
		{
			var dd:PsychUIDropDownMenu = new PsychUIDropDownMenu(x, top + y, list, function(id:Int, _) {
				pick(id);
				echoInfoKey = null;
			}, wid);
			dd.selectedIndex = sel;
			put(dd);
		}
		drop(188, 215, ECHO_HOLDS, echoHolds, i -> echoHolds = i);
		drop(164, 215, ECHO_SIDES, echoSide, i -> echoSide = i);
		drop(140, 110, ECHO_LANES, echoLanes, i -> echoLanes = i);
		drop(18, 215, ECHO_SOURCES, echoSource, i -> echoSource = i);

		setSpamPage(spamPage);
	}

	function setSpamPage(p:Int)
	{
		spamPage = p;
		for (i => list in spamPages)
			for (obj in list)
				obj.visible = obj.active = (i == p);
		for (i => b in spamPageBtns)
		{
			var on:Bool = (i == p);
			b.normalStyle = {bgColor: on ? 0xFF466EC8 : 0xFFAAAAAA, textColor: on ? FlxColor.WHITE : FlxColor.BLACK, bgAlpha: 1};
			b.bg.color = b.normalStyle.bgColor;
			b.text.color = b.normalStyle.textColor;
		}
		spamInfoKey = echoInfoKey = null;
	}

	function updateSpamTab()
	{
		if(mainBox.selectedName != 'Spam' || mainBox.isMinimized) return;
		if(spamPage == 0)
		{
			var key:String = '${totalNotes()}|${spamCountStepper.value}|${spamMultStepper.value}|${dupeStepper.value}|$curSec|${spamRangeCheck.checked}|${spamFromStepper.value}|${spamToStepper.value}';
			if(key == spamInfoKey) return;
			spamInfoKey = key;
			var click:Int = spamClickCount();
			var dupe:Float = countRangeNotes() * dupeStepper.value;
			spamInfo.text = 'Next click: +${num(click)}  |  Duplicate: +${num(dupe)}\nChart: ${num(totalNotes())} notes';
		}
		else refreshEchoInfo();
	}

	// typed compare, dynamic one crawls on a million notes
	static function byTime(a:MetaNote, b:MetaNote):Int
		return a.strumTime < b.strumTime ? -1 : (a.strumTime > b.strumTime ? 1 : 0);

	static inline function num(n:Float):String
		return FlxStringUtil.formatMoney(n, false);

	inline function spamClickCount():Int
		return Std.int(Math.max(1, Math.round(spamCountStepper.value * spamMultStepper.value)));

	inline function songEnd():Float
		return cachedSectionTimes[cachedSectionTimes.length - 1];

	function secAt(t:Float):Int
	{
		var lo:Int = 0;
		var hi:Int = PlayState.SONG.notes.length - 1;
		while(lo < hi)
		{
			var mid:Int = (lo + hi + 1) >> 1;
			if(cachedSectionTimes[mid] <= t) lo = mid;
			else hi = mid - 1;
		}
		return lo;
	}

	inline function stepMsAt(sec:Int):Float
		return cachedSectionCrochets[sec] / 4;

	function wrapLane(lane:Int, from:Int, cap:Bool):Int
	{
		var k:Int = GRID_COLUMNS_PER_PLAYER;
		var n:Int = k * GRID_PLAYERS;
		if(!cap) return ((lane % n) + n) % n;
		var side:Int = from - (from % k);
		return side + (((lane - side) % k) + k) % k;
	}

	function rangeSecs():Array<Int>
	{
		var last:Int = PlayState.SONG.notes.length - 1;
		if(!spamRangeCheck.checked) return [curSec, curSec];
		var a:Int = Std.int(FlxMath.bound(Math.min(spamFromStepper.value, spamToStepper.value), 0, last));
		var b:Int = Std.int(FlxMath.bound(Math.max(spamFromStepper.value, spamToStepper.value), 0, last));
		return [a, b];
	}

	function rangeNotes():Array<MetaNote>
	{
		var r:Array<Int> = rangeSecs();
		takeSecs(r[0], r[1]);
		var lo:Float = cachedSectionTimes[r[0]];
		var hi:Float = cachedSectionTimes[r[1] + 1];
		return [for (n in notes) if(n.strumTime >= lo && n.strumTime < hi) n];
	}

	function countRangeNotes():Float
	{
		var r:Array<Int> = rangeSecs();
		var lo:Float = cachedSectionTimes[r[0]];
		var hi:Float = cachedSectionTimes[r[1] + 1];

		var count:Float = 0;

		// count notes that are already unpacked
		for(n in notes)
			if(n.strumTime >= lo && n.strumTime < hi)
				count++;

		// count notes that are still packed
		if(pack != null)
		{
			for(s in r[0]...r[1] + 1)
			{
				var ps:NotePack.PackSec = pack.secs[s];
				if(ps != null)
					count += ps.t.length;
			}
		}

		return count;
	}

	function pushNoteData(data:Array<Dynamic>, into:Array<MetaNote>)
	{
		var n:MetaNote = createNote(data, secAt(data[0]));
		notes.push(n);
		into.push(n);
	}

	function spamExtras(first:Array<Dynamic>):Array<MetaNote>
	{
		var made:Array<MetaNote> = [];
		var total:Int = spamClickCount();
		if(total < 2) return made;
		var gap:Float = Conductor.stepCrochet / spamMultStepper.value;
		var side:Int = Math.floor(spamSideStepper.value);
		var lane:Int = first[1];
		var end:Float = songEnd();
		var start:Int = notes.length;
		for(i in 1...total)
		{
			var t:Float = first[0] + gap * i;
			if(t >= end) break;
			var data:Array<Dynamic> = first.copy();
			data[0] = t;
			data[1] = wrapLane(lane + side * i, lane, spamCap);
			pushNoteData(data, made);
		}
		sortTail(start);
		return made;
	}

	function remakeNotes(old:Array<MetaNote>, edit:Array<Dynamic>->Int->Bool, what:String)
	{
		if(old.length < 1)
		{
			showOutput('No notes to $what!', true);
			return;
		}
		resetSelectedNotes();
		var end:Float = songEnd();
		var gone:haxe.ds.ObjectMap<MetaNote, Bool> = new haxe.ds.ObjectMap();
		var made:Array<MetaNote> = [];
		for (n in old)
		{
			gone.set(n, true);
			var data:Array<Dynamic> = makeNoteDataCopy(n.songData, false);
			data[0] = n.strumTime;
			if(!edit(data, secAt(n.strumTime))) continue;
			if(data[0] < 0 || data[0] >= end) continue;
			pushNoteData(data, made);
		}
		notes = notes.filter(n -> !gone.exists(n));
		notes.sort(byTime);
		addUndoAction(MOVE_NOTE, {originalNotes: old, originalEvents: [], movedNotes: made, movedEvents: []});
		softReloadNotes();
		var lost:Int = old.length - made.length;
		showOutput('${what.charAt(0).toUpperCase() + what.substr(1)}: ${num(made.length)} notes' + (lost > 0 ? ', ${num(lost)} fell off the song' : ''));
	}

	function stretchNotes(by:Float)
	{
		remakeNotes(rangeNotes(), function(data, sec) {
			var start:Float = cachedSectionTimes[sec];
			data[0] = start + (data[0] - start) * by;
			if(data[2] != null && data[2] > 0) data[2] = data[2] * by;
			return true;
		}, 'stretch');
	}

	function shiftNotes(steps:Float)
	{
		remakeNotes(rangeNotes(), function(data, sec) {
			data[0] += steps * stepMsAt(sec);
			return true;
		}, 'shift');
	}

	function shiftLanes(by:Int)
	{
		if(by == 0) return;
		remakeNotes(rangeNotes(), function(data, _) {
			var lane:Int = data[1];
			data[1] = wrapLane(lane + by, lane, spamCap);
			return true;
		}, 'shift');
	}

	function duplicateNotes(copies:Int, steps:Float)
	{
		var src:Array<MetaNote> = rangeNotes();
		if(src.length < 1 || copies < 1)
		{
			showOutput('No notes to duplicate!', true);
			return;
		}
		resetSelectedNotes();
		var end:Float = songEnd();
		var made:Array<MetaNote> = [];
		var start:Int = notes.length;
		for (n in src)
		{
			var gap:Float = steps * stepMsAt(secAt(n.strumTime));
			for (c in 1...copies + 1)
			{
				var t:Float = n.strumTime + gap * c;
				if(t < 0 || t >= end) break;
				var data:Array<Dynamic> = makeNoteDataCopy(n.songData, false);
				data[0] = t;
				pushNoteData(data, made);
			}
		}
		sortTail(start);
		addUndoAction(ADD_NOTE, {notes: made, events: []});
		softReloadNotes();
		showOutput('Duplicated: +${num(made.length)} notes');
	}

	function removeStacked(ms:Float)
	{
		var lastIn:Map<Int, Float> = [];
		var gone:Array<MetaNote> = [];
		for (n in rangeNotes())
		{
			var lane:Int = n.songData[1];
			var prev:Null<Float> = lastIn.get(lane);
			if(prev != null && n.strumTime - prev <= Math.max(ms, 0.001))
			{
				gone.push(n);
				continue;
			}
			lastIn.set(lane, n.strumTime);
		}
		if(gone.length < 1)
		{
			showOutput('No stacked notes found.');
			return;
		}
		resetSelectedNotes();
		var map:haxe.ds.ObjectMap<MetaNote, Bool> = new haxe.ds.ObjectMap();
		for (n in gone) map.set(n, true);
		notes = notes.filter(n -> !map.exists(n));
		addUndoAction(DELETE_NOTE, {notes: gone, events: []});
		softReloadNotes();
		showOutput('Removed ${num(gone.length)} stacked notes');
	}

	function echoSourceNotes():Array<MetaNote>
	{
		var lo:Float = cachedSectionTimes[curSec];
		var hi:Float = cachedSectionTimes[curSec + 1];
		if(echoSource == 1)
		{
			var step:Float = stepMsAt(curSec);
			var start:Float = lo;
			lo = start + echoFromStepper.value * step - 0.001;
			hi = start + echoToStepper.value * step - 0.001;
		}
		return [for (n in notes) if(n.strumTime >= lo && n.strumTime < hi) n];
	}

	function echoLength(src:Array<MetaNote>, step:Float):{length:Float, minGap:Float}
	{
		var minGap:Float = -1;
		for (i in 1...src.length)
		{
			var d:Float = src[i].strumTime - src[i - 1].strumTime;
			if(d > 0.5 && (minGap < 0 || d < minGap)) minGap = d;
		}
		var first:Float = src[0].strumTime;
		var last:Float = src[src.length - 1].strumTime;
		var len:Float = echoLengthStepper.value > 0 ? echoLengthStepper.value * step : (last - first) + (minGap > 0 ? minGap : step);
		return {length: len, minGap: minGap};
	}

	function refreshEchoInfo()
	{
		var key:String = '$curSec|${totalNotes()}|$echoSource|${echoFromStepper.value}|${echoToStepper.value}|${echoCountStepper.value}|${echoRatioStepper.value}|${echoGapStepper.value}|${echoLengthStepper.value}';
		if(key == echoInfoKey) return;
		echoInfoKey = key;

		var src:Array<MetaNote> = echoSourceNotes();
		if(src.length < 1)
		{
			echoInfo.text = echoSource == 1 ? 'No notes between those steps.' : 'No notes in this section.';
			return;
		}
		var step:Float = stepMsAt(curSec);
		var len:Float = echoLength(src, step).length;
		var copies:Int = Std.int(echoCountStepper.value);
		var ratio:Float = echoRatioStepper.value;
		var pieces:Float = copies + 1;
		var sum:Float = ratio == 1 ? pieces : (1 - Math.pow(ratio, pieces)) / (1 - ratio);
		var end:Float = src[0].strumTime - cachedSectionTimes[curSec] + copies * echoGapStepper.value * step + len * sum;
		var parts:Array<String> = [];
		var scale:Float = 1;
		for (k in 0...Std.int(Math.min(pieces, 5)))
		{
			parts.push(k < 4 ? Std.string(FlxMath.roundDecimal(len * scale / step, 3)) : '...');
			scale *= ratio;
		}
		echoInfo.text = '+${num(src.length * copies)} notes, ends at step ${FlxMath.roundDecimal(end / step, 3)}\n(' + parts.join(' + ') + ' steps)';
	}

	function echoPattern()
	{
		var src:Array<MetaNote> = echoSourceNotes();
		if(src.length < 1)
		{
			showOutput(echoSource == 1 ? 'No notes between those steps.' : 'No notes in this section.', true);
			return;
		}
		var copies:Int = Std.int(echoCountStepper.value);
		if(src.length * copies > 500000)
		{
			showOutput('That would add ${num(src.length * copies)} notes, lower Echoes first.', true);
			return;
		}

		var step:Float = stepMsAt(curSec);
		var snapMs:Float = Conductor.stepCrochet * 16 / curQuant;
		var snapBase:Float = cachedSectionTimes[curSec];
		var len:Float = echoLength(src, step).length;
		var ratio:Float = echoRatioStepper.value;
		var gap:Float = echoGapStepper.value * step;
		var shift:Int = Math.floor(echoShiftStepper.value);
		var k:Int = GRID_COLUMNS_PER_PLAYER;
		var holdMin:Float = step / 12;
		var end:Float = songEnd();
		var first:Float = src[0].strumTime;

		var taken:Map<String, Bool> = null;
		if(echoSkip)
		{
			taken = [];
			for(n in notes)
				if(n.strumTime >= first) taken.set(Math.fround(n.strumTime * 1000) + ':' + n.songData[1], true);
		}

		resetSelectedNotes();
		var made:Array<MetaNote> = [];
		var start:Int = notes.length;
		var skipped:Int = 0;
		var hitEnd:Bool = false;
		var scale:Float = 1;
		var nextStart:Float = first + len;
		for (c in 1...copies + 1)
		{
			var copyStart:Float = nextStart + gap;
			scale *= ratio;
			nextStart = copyStart + len * scale;
			if(!(len * scale > 0)) break;

			for (note in src)
			{
				var t:Float = copyStart + (note.strumTime - first) * scale;
				if(echoSnap && snapMs > 0) t = snapBase + Math.round((t - snapBase) / snapMs) * snapMs;
				if(t >= end)
				{
					hitEnd = true;
					break;
				}

				var lane:Int = note.songData[1];
				var local:Int = lane % k;
				var side:Int = lane - local;
				switch(echoLanes)
				{
					case 1: local = k - 1 - local;
					case 2: if(c % 2 == 1) local = k - 1 - local;
					case 3: if(spamCap) local = (((local + shift * c) % k) + k) % k;
					default:
				}
				lane = side + local;
				if(echoLanes == 3 && !spamCap) lane = wrapLane(lane + shift * c, lane, false);
				if(echoSide == 1 || (echoSide == 2 && c % 2 == 1)) lane = (lane + k) % (k * GRID_PLAYERS);

				if(taken != null)
				{
					var tk:String = Math.fround(t * 1000) + ':' + lane;
					if(taken.exists(tk))
					{
						skipped++;
						continue;
					}
					taken.set(tk, true);
				}

				var data:Array<Dynamic> = makeNoteDataCopy(note.songData, false);
				data[0] = t;
				data[1] = lane;
				var hold:Float = data[2] != null ? data[2] : 0;
				if(hold > 0)
				{
					switch(echoHolds)
					{
						case 0:
							hold *= scale;
							if(hold < holdMin) hold = 0;
						case 1:
							var room:Float = nextStart - t;
							if(hold > room) hold = room > holdMin ? room : 0;
						default:
							hold = 0;
					}
					data[2] = hold;
				}
				pushNoteData(data, made);
			}
			if(hitEnd) break;
		}

		sortTail(start);
		addUndoAction(ADD_NOTE, {notes: made, events: []});
		softReloadNotes();
		echoInfoKey = null;
		var msg:String = 'Echo added ${num(made.length)} notes';
		if(skipped > 0) msg += ', skipped ${num(skipped)}';
		if(hitEnd) msg += ', stopped at the end of the song';
		showOutput(msg);
	}

	var npsGraph:ChartNpsGraph;
	var lilChars:ChartLilChars;
	function seekTo(t:Float)
	{
		if(FlxG.sound.music == null) return;
		if(FlxG.sound.music.playing) setSongPlaying(false);
		FlxG.sound.music.time = FlxMath.bound(t, 0, FlxG.sound.music.length - 1);
		vocals.time = opponentVocals.time = FlxG.sound.music.time;
		Conductor.songPosition = FlxG.sound.music.time;
		loadSection(secAt(FlxG.sound.music.time));
	}

	var songNameInputText:PsychUIInputText;
	var allowVocalsCheckBox:PsychUICheckBox;

	var bpmStepper:PsychUINumericStepper;
	var scrollSpeedStepper:PsychUINumericStepper;
	var audioOffsetStepper:PsychUINumericStepper;

	var stageDropDown:PsychUIDropDownMenu;
	var playerDropDown:PsychUIDropDownMenu;
	var opponentDropDown:PsychUIDropDownMenu;
	var girlfriendDropDown:PsychUIDropDownMenu;
	
	function addSongTab()
	{
		var tab_group = mainBox.getTab('Song').menu;
		var objX = 10;
		var objY = 25;

		songNameInputText = new PsychUIInputText(objX, objY, 100, 'None', 8);
		songNameInputText.onChange = function(old:String, cur:String) PlayState.SONG.song = cur;

		allowVocalsCheckBox = new PsychUICheckBox(objX, objY + 20, 'Allow Vocals', 80, function()
		{
			PlayState.SONG.needsVoices = allowVocalsCheckBox.checked;
			loadMusic();
		});
		var reloadAudioButton:PsychUIButton = new PsychUIButton(objX + 120, objY, 'Reload Audio', function() loadMusic(true), 80);

		#if mac
		var reloadJsonButton:PsychUIButton = new PsychUIButton(objX + 205, objY, 'Reload Chart', function()
		{
			var cur = Paths.formatToSongPath(songNameInputText.text);
			var curdiff = Highscore.formatSong(cur, PlayState.storyDifficulty);
			var diff = false;
			var loadedChart:SwagSong = try {
				diff = true;
				Song.getChart(curdiff, cur);
			} catch (e) {
				diff = false;
				Song.getChart(cur, cur);
			}
			if(loadedChart == null || !Reflect.hasField(loadedChart, 'song')) //Check if chart is ACTUALLY a chart and valid
			{
				showOutput('Error: File loaded is not a Psych Engine/FNF 0.2.x.x chart.', true);
				return;
			}

			var func:Void->Void = function()
			{
				loadChart(loadedChart);
				Song.chartPath = diff ? curdiff : cur;
				reloadNotesDropdowns();
				prepareReload();
				showOutput('Opened chart "${diff ? curdiff : cur}" successfully!');
			}
					
			if(!ignoreProgressCheckBox.checked) openSubState(new Prompt('Warning: Any unsaved progress\nwill be lost.', func));
			else func();
		}, 80);
		#end

		objY += 65;
		//(x:Float = 0, y:Float = 0, step:Float = 1, defValue:Float = 0, min:Float = -999, max:Float = 999, decimals:Int = 0, ?wid:Int = 60, ?isPercent:Bool = false)
		bpmStepper = new PsychUINumericStepper(objX, objY, 1, 1, 1, Math.POSITIVE_INFINITY, 3);
		bpmStepper.onValueChange = function()
		{
			var oldTimes:Array<Float> = cachedSectionTimes.copy();
			PlayState.SONG.bpm = bpmStepper.value;
			adaptNotesToNewTimes(oldTimes);
		};

		scrollSpeedStepper = new PsychUINumericStepper(objX + 90, objY, 0.1, 1, 0.1, Math.POSITIVE_INFINITY, 2);
		scrollSpeedStepper.onValueChange = function() PlayState.SONG.speed = scrollSpeedStepper.value;

		audioOffsetStepper = new PsychUINumericStepper(objX + 180, objY, 1, 0, -500, 500, 0);
		audioOffsetStepper.onValueChange = function()
		{
			PlayState.SONG.offset = audioOffsetStepper.value;
			Conductor.offset = audioOffsetStepper.value;
			updateWaveform();
		};

		var keysStepper:PsychUINumericStepper = new PsychUINumericStepper(objX + 90, objY - 35, 1, GRID_COLUMNS_PER_PLAYER, 1, ExtraKeys.MAX_KEYS, 0);
		var keysButton:PsychUIButton = new PsychUIButton(objX + 190, objY - 37, 'Set Key Count', function()
		{
			var keys:Int = Std.int(keysStepper.value);
			if(keys == GRID_COLUMNS_PER_PLAYER) return;

			if(keys < GRID_COLUMNS_PER_PLAYER) openSubState(new Prompt('Notes past lane $keys will be deleted.\n\nProceed?', function() changeKeyCount(keys)));
			else changeKeyCount(keys);
		}, 90);
		tab_group.add(keysStepper);
		tab_group.add(keysButton);

		tab_group.add(new FlxText(songNameInputText.x, songNameInputText.y - 15, 80, 'Song Name:'));
		tab_group.add(songNameInputText);
		tab_group.add(allowVocalsCheckBox);
		tab_group.add(reloadAudioButton);
		#if mac
		tab_group.add(reloadJsonButton);
		#end

		// Find characters
		var characters:Array<String> = [];
		//
		
		objY += 40;
		playerDropDown = new PsychUIDropDownMenu(objX, objY, [''], function(id:Int, character:String)
		{
			PlayState.SONG.player1 = character;
			updateJsonData();
			updateHeads(true);
			loadMusic();
			trace('selected $character');
		});
		stageDropDown = new PsychUIDropDownMenu(objX + 140, objY, [''], function(id:Int, stage:String)
		{
			PlayState.SONG.stage = stage;
			StageData.loadDirectory(PlayState.SONG);
			trace('selected $stage');
		});
		
		opponentDropDown = new PsychUIDropDownMenu(objX, objY + 40, [''], function(id:Int, character:String)
		{
			PlayState.SONG.player2 = character;
			updateJsonData();
			updateHeads(true);
			loadMusic();
			trace('selected $character');
		});
		
		girlfriendDropDown = new PsychUIDropDownMenu(objX, objY + 80, [''], function(id:Int, character:String)
		{
			PlayState.SONG.gfVersion = character;
			trace('selected $character');
		});
		
		tab_group.add(new FlxText(bpmStepper.x, bpmStepper.y - 15, 50, 'BPM:'));
		tab_group.add(new FlxText(scrollSpeedStepper.x, scrollSpeedStepper.y - 15, 80, 'Scroll Speed:'));
		tab_group.add(new FlxText(audioOffsetStepper.x, audioOffsetStepper.y - 15, 100, 'Audio Offset (ms):'));
		tab_group.add(bpmStepper);
		tab_group.add(scrollSpeedStepper);
		tab_group.add(audioOffsetStepper);

		//dropdowns
		tab_group.add(new FlxText(stageDropDown.x, stageDropDown.y - 15, 80, 'Stage:'));
		tab_group.add(new FlxText(playerDropDown.x, playerDropDown.y - 15, 80, 'Player:'));
		tab_group.add(new FlxText(opponentDropDown.x, opponentDropDown.y - 15, 80, 'Opponent:'));
		tab_group.add(new FlxText(girlfriendDropDown.x, girlfriendDropDown.y - 15, 80, 'Girlfriend:'));
		tab_group.add(stageDropDown);
		tab_group.add(girlfriendDropDown);
		tab_group.add(opponentDropDown);
		tab_group.add(playerDropDown);
	}

	function addFileTab()
	{
		var tab = upperBox.getTab('File');
		var tab_group = tab.menu;
		var btnX = tab.x - upperBox.x;
		var btnY = 1;
		var btnWid = Std.int(tab.width);

		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  New', function()
		{
			var func:Void->Void = function()
			{
				openNewChart();
				reloadNotesDropdowns();
				prepareReload();
			}

			if(!ignoreProgressCheckBox.checked) openSubState(new Prompt('Are you sure you want to start over?', func));
			else func();
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		btnY++;
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Open Chart...', function()
		{
			if(!fileDialog.completed) return;
			upperBox.isMinimized = true;
			upperBox.bg.visible = false;

			//nah bro, thats la sus!
			fileDialog.open(null, null, [new openfl.net.FileFilter('Charts', '*.thr;*.json')], function()
			{
				var path:String = fileDialog.path;
				if(notefield.chart.ThrChart.isThr(path))
				{
					var func:Void->Void = function()
					{
						readChartAsync(path, function(song:SwagSong)
						{
							if(song == null || song.notes == null)
							{
								showOutput('Error: "$path" doesn\'t look like a chart', true);
								return;
							}
							loadChart(song);
							Song.chartPath = path;
							reloadNotesDropdowns();
							prepareReload();
							showOutput('Opened chart "$path" successfully!');
						});
					}

					if(!ignoreProgressCheckBox.checked) openSubState(new Prompt('Warning: Any unsaved progress\nwill be lost.', func));
					else func();
					return;
				}

				try
				{
					var filePath:String = path.replace('\\', '/');
					var loadedChart:SwagSong = Song.parseJSON(fileDialog.data, filePath.substr(filePath.lastIndexOf('/')));
					if(loadedChart == null || !Reflect.hasField(loadedChart, 'song')) //Check if chart is ACTUALLY a chart and valid
					{
						showOutput('Error: File loaded is not a Psych Engine/FNF 0.2.x.x chart.', true);
						return;
					}

					var func:Void->Void = function()
					{
						loadChart(loadedChart);
						Song.chartPath = fileDialog.path;
						reloadNotesDropdowns();
						prepareReload();
						showOutput('Opened chart "${Song.chartPath}" successfully!');
					}
					
					if(!ignoreProgressCheckBox.checked) openSubState(new Prompt('Warning: Any unsaved progress\nwill be lost.', func));
					else func();
				}
				catch(e:Exception)
				{
					showOutput('Error: ${e.message}', true);
					trace(e.stack);
				}
			});
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		if(SHOW_EVENT_COLUMN)
		{
			btnY += 20;
			var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Open Events...', function()
			{
				if(!fileDialog.completed) return;
				upperBox.isMinimized = true;
				upperBox.bg.visible = false;
	
				fileDialog.open(function()
				{
					try
					{
						var filePath:String = fileDialog.path.replace('\\', '/');
						var eventsFile:SwagSong = Song.parseJSON(fileDialog.data, filePath.substr(filePath.lastIndexOf('/')));
						if(eventsFile == null || Reflect.hasField(eventsFile, 'scrollSpeed') || eventsFile.events == null)
						{
							showOutput('Error: File loaded is not a Psych Engine chart/events file.', true);
							return;
						}
	
						var loadedEvents:Array<Dynamic> = eventsFile.events;
						if(loadedEvents.length < 1)
						{
							showOutput('Events file loaded is empty.', true);
							return;
						}
	
						openSubState(new BasePrompt('Events Found! Choose an action.',
							function(state:BasePrompt)
							{
								var btnY = 390;
								var btn:PsychUIButton = new PsychUIButton(0, btnY, 'Replace All', function()
								{
									for (event in events)
									{
										if(event != null)
										{
											event.destroy();
											selectedNotes.remove(event);
										}
									}
									undoActions = [];
									events = [];
	
									for (event in loadedEvents)
										events.push(createEvent(event));
	
									softReloadNotes();
									state.close();
									showOutput('Events loaded successfully!');
								});
								btn.normalStyle.bgColor = FlxColor.RED;
								btn.normalStyle.textColor = FlxColor.WHITE;
								btn.screenCenter(X);
								btn.x -= 125;
								btn.cameras = state.cameras;
								state.add(btn);
								
								var btn:PsychUIButton = new PsychUIButton(0, btnY, 'Add', function()
								{
									for (event in loadedEvents)
										events.push(createEvent(event));
	
									softReloadNotes();
									state.close();
									showOutput('Events added successfully!');
								});
								btn.screenCenter(X);
								btn.cameras = state.cameras;
								state.add(btn);
						
								var btn:PsychUIButton = new PsychUIButton(0, btnY, 'Cancel', state.close);
								btn.screenCenter(X);
								btn.x += 125;
								btn.cameras = state.cameras;
								state.add(btn);
							}
						));
					}
					catch(e:Exception)
					{
						showOutput('Error: ${e.message}', true);
						trace(e.stack);
					}
				});
			}, btnWid);
			btn.text.alignment = LEFT;
			tab_group.add(btn);
		}

		btnY++;
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Save', function()
		{
			if(!fileDialog.completed) return;
			upperBox.isMinimized = true;
			upperBox.bg.visible = false;

			saveChart();
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Save as...', function()
		{
			if(!fileDialog.completed) return;
			upperBox.isMinimized = true;
			upperBox.bg.visible = false;

			openSaveWindow();
		},btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		if(SHOW_EVENT_COLUMN)
		{
			btnY += 20;
			var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Save Events...', function()
			{
				if(!fileDialog.completed) return;
				upperBox.isMinimized = true;
	
				updateChartData();
				fileDialog.save('events.json', PsychJsonPrinter.print({events: PlayState.SONG.events, format: 'psych_v1'}, ['events']),
					function() showOutput('Events saved successfully to: ${fileDialog.path}'), null,
					function() showOutput('Error on saving events!', true));
			}, btnWid);
			btn.text.alignment = LEFT;
			tab_group.add(btn);
		}

		btnY++;
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Reload Chart', function()
		{
			var func:Void->Void = function()
			{
				var path:String = findChart();
				if(path == null)
				{
					showOutput('Couldn\'t find a chart for "${PlayState.SONG.song}" (${Difficulty.getString()})', true);
					return;
				}

				readChartAsync(path, function(reloadedChart:SwagSong)
				{
					loadChart(reloadedChart);
					Song.chartPath = path;
					reloadNotesDropdowns();
					prepareReload();
					showOutput('Reloaded "$path"');
				});
			}

			if(!ignoreProgressCheckBox.checked) openSubState(new Prompt('This will clear current progress.\n\nProceed?', func));
			else func();
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);
		
		btnY++;
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Update (Legacy)...', function()
		{
			if(!fileDialog.completed) return;
			upperBox.isMinimized = true;
			upperBox.bg.visible = false;

			fileDialog.open(function()
			{
				var oldSong = PlayState.SONG;
				try
				{
					var filePath:String = fileDialog.path.replace('\\', '/');
					filePath = filePath.substring(filePath.lastIndexOf('/')+1, filePath.lastIndexOf('.'));

					var loadedChart:SwagSong = Song.parseJSON(fileDialog.data, filePath, '');
					if(loadedChart == null || !Reflect.hasField(loadedChart, 'song')) //Check if chart is ACTUALLY a chart and valid
					{
						showOutput('Error: File loaded is not a Psych Engine 0.x.x/FNF 0.2.x.x chart.', true);
						return;
					}

					var fmt:String = loadedChart.format;
					if(fmt == null || fmt.length < 1)
						fmt = loadedChart.format = 'unknown';

					if(!fmt.startsWith('psych_v1'))
					{
						loadedChart.format = 'psych_v1_convert';
						Song.convert(loadedChart);
						File.saveContent(fileDialog.path, PsychJsonPrinter.print(loadedChart, ['sectionNotes', 'events']));
						showOutput('Updated "$filePath" from format "$fmt" to "psych_v1" successfully!');
					}
					else showOutput('Chart is already up-to-date! Format: "$fmt"', true);
				}
				catch(e:Exception)
				{
					showOutput('Error: ${e.message}', true);
					trace(e.stack);
				}
			});
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		btnY++;
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Preview (F12)', openEditorPlayState, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);
		
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Playtest (Enter)', goToPlayState, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		btnY++;
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Exit', function()
		{
			PlayState.chartingMode = false;
			MusicBeatState.switchState(new states.editors.MasterEditorMenu());
			FlxG.sound.playMusic(Paths.music('freakyMenu'));
			FlxG.mouse.visible = false;
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);
	}

	function findChart():String
	{
		if(Song.chartPath != null && FileSystem.exists(notefield.chart.ThrChart.diskPath(Song.chartPath)))
		{
			var low:String = Song.chartPath.toLowerCase();
			if(low.endsWith('.json') || notefield.chart.ThrChart.isThr(low)) return Song.chartPath;
		}

		var song:String = Paths.formatToSongPath(PlayState.SONG.song);
		var names:Array<String> = ['$song${Difficulty.getFilePath()}', song];
		if(Difficulty.getFilePath().length > 1) names.push(Difficulty.getFilePath().substr(1));
		var dirs:Array<String> = [];
		#if MODS_ALLOWED
		dirs.push(Paths.modFolders('data/$song/'));
		dirs.push(Paths.mods('data/$song/'));
		#end
		dirs.push(Paths.getSharedPath('data/$song/'));
		dirs.push('assets/data/$song/');

		// .thr wins like in game
		for(name in names)
			for (dir in dirs)
				for (ext in ['.thr', '.json'])
					if(FileSystem.exists(dir + name + ext)) return dir + name + ext;
		return null;
	}

	var splitPaths:Array<String> = [];
	var splitIndex:Int = -1;
	var splitTxt:FlxText;
	var splitDropDown:PsychUIDropDownMenu;
	function makeSplitPicker()
	{
		if(upperBox == null) return;
		if(splitDropDown != null)
		{
			if(PsychUIInputText.focusOn == splitDropDown) PsychUIInputText.focusOn = null;
			remove(splitDropDown, true);
			splitDropDown.destroy();
			splitDropDown = null;
		}
		if(splitTxt != null)
		{
			remove(splitTxt, true);
			splitTxt.destroy();
			splitTxt = null;
		}
		splitPaths = [];
		splitIndex = -1;
		#if sys
		if(!ClientPrefs.data.runSplitCharts || PlayState.SONG == null) return;

		var cur:String = findChart();
		var main:String = cur;
		if(main == null)
		{
			// no chart picked yet, any chart in the folder works as a starting point
			var song:String = Paths.formatToSongPath(PlayState.SONG.song);
			var dirs:Array<String> = [];
			#if MODS_ALLOWED
			dirs.push(Paths.modFolders('data/$song/'));
			dirs.push(Paths.mods('data/$song/'));
			#end
			dirs.push(Paths.getSharedPath('data/$song/'));
			dirs.push('assets/data/$song/');
			for (dir in dirs)
			{
				if(main != null) break;
				if(!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) continue;
				var names:Array<String> = FileSystem.readDirectory(dir);
				names.sort((a, b) -> Reflect.compare(natKey(a), natKey(b)));
				for(n in names)
					if(notefield.chart.ChartLoader.isChart(n) && !n.toLowerCase().startsWith('dialogue') && !FileSystem.isDirectory(dir + n))
					{
						main = dir + n;
						break;
					}
			}
		}
		if(main == null) return;

		var paths:Array<String> = notefield.chart.ChartLoader.splitFiles(main);
		if(paths.length < 2) return;

		var bundles:Map<String, Array<String>> = new Map();
		var labels:Map<String, String> = new Map();
		for (p in paths)
		{
			var disk:String = notefield.chart.ThrChart.diskPath(p).replace('\\', '/');
			var file:String = haxe.io.Path.withoutDirectory(disk);
			var part:Int = notefield.chart.ThrChart.partOf(p);
			var label:String = file;
			if(part > 0)
			{
				if(!bundles.exists(disk)) bundles.set(disk, notefield.chart.ThrChart.partNames(disk));
				var pn:Array<String> = bundles.get(disk);
				label = (part < pn.length && pn[part] != '' ? pn[part] : 'part ${part + 1}') + ' (in $file)';
			}
			labels.set(p, label);
		}
		paths.sort((a, b) -> Reflect.compare(natKey(labels.get(a)), natKey(labels.get(b))));
		splitPaths = paths;
		if(cur != null) splitIndex = paths.indexOf(cur);

		var at:Int = members.indexOf(upperBox);
		splitTxt = new FlxText(40, 70, 260, '', 12);
		splitTxt.borderSize = 1;
		splitTxt.borderStyle = OUTLINE_FAST;
		splitTxt.scrollFactor.set();
		splitTxt.cameras = [camUI];
		insert(at, splitTxt);

		splitDropDown = new PsychUIDropDownMenu(40, 90, [for (p in paths) labels.get(p)], function(id:Int, _) pickSplitChart(id), 260);
		splitDropDown.scrollFactor.set();
		splitDropDown.cameras = [camUI];
		splitDropDown.selectedIndex = splitIndex;
		insert(at + 1, splitDropDown);
		updateSplitTxt();
		#end
	}

	function updateSplitTxt()
	{
		if(splitTxt == null) return;
		if(splitIndex < 0)
		{
			splitTxt.text = '${splitPaths.length} split charts here';
			return;
		}
		var size:String = '';
		#if sys
		try {
			size = ' (' + (Math.round(FileSystem.stat(notefield.chart.ThrChart.diskPath(splitPaths[splitIndex])).size / 1048576 * 100) / 100) + ' MB)';
		} catch(e:Dynamic) {}
		#end
		if(notefield.chart.ThrChart.isThr(splitPaths[splitIndex])) size = ''; // whole bundle size means nothing here lol
		splitTxt.text = 'Split Chart ${splitIndex + 1}/${splitPaths.length}$size';
	}

	function pickSplitChart(id:Int)
	{
		ignoreClickForThisFrame = true;
		if(id < 0 || id >= splitPaths.length || id == splitIndex) return;
		var path:String = splitPaths[id];
		var func:Void->Void = function()
		{
			readChartAsync(path, function(song:SwagSong)
			{
				if(song == null || song.notes == null)
				{
					showOutput('Error: "$path" doesn\'t look like a chart', true);
					return;
				}
				loadChart(song);
				Song.chartPath = path;
				reloadNotesDropdowns();
				prepareReload();
				showOutput('Opened "$path"');
			});
		}
		var back:Void->Void = function() if(splitDropDown != null) splitDropDown.selectedIndex = splitIndex;

		if(!ignoreProgressCheckBox.checked) openSubState(new Prompt('Switching charts clears current progress.\n\nProceed?', func, back));
		else func();
	}

	// so part 10 comes after part 9 and not after part 1 smh
	static function natKey(s:String):String
		return ~/[0-9]+/g.map(s.toLowerCase(), r -> StringTools.lpad(r.matched(0), '0', 12));

	var lockedEvents:Bool = false;
	function addEditTab()
	{
		var tab = upperBox.getTab('Edit');
		var tab_group = tab.menu;
		var btnX = tab.x - upperBox.x;
		var btnY = 1;
		var btnWid = Std.int(tab.width);

		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Undo', undo, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Redo', redo, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		btnY++;
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Select All', function()
		{
			liveCur();
			var sel = selectedNotes;
			selectedNotes = curRenderedNotes.members.copy();
			addUndoAction(SELECT_NOTE, {old: sel, current: selectedNotes.copy()});
			onSelectNote();
			trace('Notes selected: ' + selectedNotes.length);
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		if(SHOW_EVENT_COLUMN)
		{
			btnY++;
			btnY += 20;
			var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Lock Events', btnWid);
			btn.onClick = function()
			{
				lockedEvents = !lockedEvents;
				if(lockedEvents) btn.text.text = '  Unlock Events';
				else btn.text.text = '  Lock Events';
				eventLockOverlay.visible = lockedEvents;
	
				if(selectedNotes.length >= 1)
				{
					var sel = selectedNotes;
					var onlyNotes = selectedNotes.filter((note:MetaNote) -> !note.isEvent);
					resetSelectedNotes();
					selectedNotes = onlyNotes;
					addUndoAction(SELECT_NOTE, {old: sel, current: selectedNotes.copy()});
					if(selectedNotes.length == 1) onSelectNote();
				}
				softReloadNotes();
			};
			btn.text.alignment = LEFT;
			tab_group.add(btn);
		}
		
		btnY++;
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Clear All Notes', function()
		{
			var func:Void->Void = function()
			{
				resetSelectedNotes();
				addUndoAction(DELETE_NOTE, {notes: notes.copy(), pack: pack});
				pack = new NotePack(GRID_COLUMNS_PER_PLAYER);
				notes = [];
				forceDataUpdate = true;
				loadSection();
			}

			if(!ignoreProgressCheckBox.checked) openSubState(new Prompt('Delete all Notes in the song?', func));
			else func();
		}, btnWid);
		btn.normalStyle.bgColor = FlxColor.RED;
		btn.normalStyle.textColor = FlxColor.WHITE;
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		if(SHOW_EVENT_COLUMN)
		{
			btnY += 20;
			var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Clear All Events', function()
			{
				var func:Void->Void = function()
				{
					resetSelectedNotes();
					addUndoAction(DELETE_NOTE, {events: events.copy()});
					events = [];
					loadSection();
				}
	
				if(!ignoreProgressCheckBox.checked) openSubState(new Prompt('Delete all Events in the song?', func));
				else func();
			}, btnWid);
			btn.normalStyle.bgColor = FlxColor.RED;
			btn.normalStyle.textColor = FlxColor.WHITE;
			btn.text.alignment = LEFT;
			tab_group.add(btn);
		}
	}

	var showLastGridButton:PsychUIButton;
	var showNextGridButton:PsychUIButton;
	var noteTypeLabelsButton:PsychUIButton;
	var vortexEditorButton:PsychUIButton;
	function addViewTab()
	{
		var tab = upperBox.getTab('View');
		var tab_group = tab.menu;
		var btnX = tab.x - upperBox.x;
		var btnY = 1;
		var btnWid = Std.int(tab.width);

		if(chartEditorSave.data.waveformEnabled != null)
			waveformEnabled = chartEditorSave.data.waveformEnabled;
		if(chartEditorSave.data.waveformTarget != null)
			waveformTarget = chartEditorSave.data.waveformTarget;
		if(chartEditorSave.data.waveformColor != null)
			waveformSprite.color = CoolUtil.colorFromString(chartEditorSave.data.waveformColor);

		showLastGridButton = new PsychUIButton(btnX, btnY, '', function()
		{
			showPreviousSection = !showPreviousSection;
			updateGridVisibility();
		}, btnWid);
		showLastGridButton.text.alignment = LEFT;
		tab_group.add(showLastGridButton);

		btnY += 20;
		showNextGridButton = new PsychUIButton(btnX, btnY, '', function()
		{
			showNextSection = !showNextSection;
			updateGridVisibility();
		}, btnWid);
		showNextGridButton.text.alignment = LEFT;
		tab_group.add(showNextGridButton);

		btnY++;
		btnY += 20;
		noteTypeLabelsButton = new PsychUIButton(btnX, btnY, '', function()
		{
			showNoteTypeLabels = !showNoteTypeLabels;
			updateGridVisibility();
		}, btnWid);
		noteTypeLabelsButton.text.alignment = LEFT;
		tab_group.add(noteTypeLabelsButton);

		btnY++;
		btnY += 20;
		vortexEditorButton = new PsychUIButton(btnX, btnY, vortexEnabled ? '  Vortex Editor ON' : '  Vortex Editor OFF', function()
		{
			vortexEnabled = !vortexEnabled;
			chartEditorSave.data.vortex = vortexEnabled;
			vortexIndicator.visible = strumLineNotes.visible = strumLineNotes.active = vortexEnabled;
			vortexEditorButton.text.text = vortexEnabled ? '  Vortex Editor ON' : '  Vortex Editor OFF';

			for (note in strumLineNotes)
			{
				note.playAnim('static');
				note.resetAnim = 0;
			}
			prevGridBg.vortexLineEnabled = gridBg.vortexLineEnabled = nextGridBg.vortexLineEnabled = vortexEnabled;
		}, btnWid);
		vortexEditorButton.text.alignment = LEFT;
		tab_group.add(vortexEditorButton);
		
		btnY++;
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Waveform...', function()
		{
			ClientPrefs.toggleVolumeKeys(false);
			openSubState(new BasePrompt(320, 200, 'Waveform Settings',
				function(state:BasePrompt) {
					upperBox.isMinimized = true;
					upperBox.bg.visible = false;

					var btn:PsychUIButton = new PsychUIButton(state.bg.x + state.bg.width - 40, state.bg.y, 'X', state.close, 40);
					btn.cameras = state.cameras;
					state.add(btn);

					var check:PsychUICheckBox = new PsychUICheckBox(state.bg.x + 40, state.bg.y + 80, 'Enabled', 60);
					check.onClick = function()
					{
						chartEditorSave.data.waveformEnabled = waveformEnabled = check.checked;
						updateWaveform();
					};
					check.cameras = state.cameras;
					check.checked = waveformEnabled;
					state.add(check);

					var waveformC:String = '0000FF';
					if(chartEditorSave.data.waveformColor != null)
						waveformC = chartEditorSave.data.waveformColor;

					var input:PsychUIInputText = new PsychUIInputText(check.x, check.y + 50, 60, waveformC, 10);
					input.onChange = function(old:String, cur:String)
					{
						chartEditorSave.data.waveformColor = cur;
						waveformSprite.color = CoolUtil.colorFromString(cur);
					}
					input.maxLength = 6;
					input.filterMode = ONLY_HEXADECIMAL;
					input.cameras = state.cameras;
					input.forceCase = UPPER_CASE;

					var options:Array<WaveformTarget> = [INST, PLAYER, OPPONENT];
					var radioGrp:PsychUIRadioGroup = new PsychUIRadioGroup(check.x + 120, check.y, ['Instrumental', 'Main Vocals', 'Opponent Vocals']);
					radioGrp.cameras = state.cameras;
					radioGrp.onClick = function()
					{
						waveformTarget = chartEditorSave.data.waveformTarget = options[radioGrp.checked];
						updateWaveform();
					};
					radioGrp.checked = options.indexOf(waveformTarget);
					state.add(radioGrp);

					var txt1:FlxText = new FlxText(input.x, input.y - 15, 80, 'Color (Hex):');
					txt1.cameras = state.cameras;
					state.add(txt1);
					state.add(input);
				}
			));
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Go to...', function()
		{
			upperBox.isMinimized = true;
			upperBox.bg.visible = false;
			openSubState(new BasePrompt(420, 200, 'Go to Time/Section:',
				function(state:BasePrompt)
				{
					var curTime:Float = Conductor.songPosition;
					var currentSec:Int = curSec;

					var timeStepper:PsychUINumericStepper = new PsychUINumericStepper(state.bg.x + 100, state.bg.y + 90, 1, Math.floor(curTime)/1000, 0, FlxG.sound.music.length/1000 - 0.01, 2, 80);
					timeStepper.cameras = state.cameras;
					var sectionStepper:PsychUINumericStepper = new PsychUINumericStepper(timeStepper.x + 160, timeStepper.y, 1, currentSec, 0, PlayState.SONG.notes.length - 1, 0);
					sectionStepper.cameras = state.cameras;

					var txt1:FlxText = new FlxText(timeStepper.x, timeStepper.y - 15, 100, 'Time (in seconds):');
					var txt2:FlxText = new FlxText(sectionStepper.x, sectionStepper.y - 15, 100, 'Section:');
					txt1.cameras = state.cameras;
					txt2.cameras = state.cameras;
					state.add(txt1);
					state.add(txt2);
					state.add(timeStepper);
					state.add(sectionStepper);

					var timeTxt:FlxText = new FlxText(15, state.bg.y + state.bg.height - 75, 230, '', 16);
					timeTxt.alignment = CENTER;
					timeTxt.screenCenter(X);
					timeTxt.cameras = state.cameras;
					state.add(timeTxt);
					function updateTime()
					{
						var tm:String = FlxStringUtil.formatTime(curTime / 1000, true);
						var ln:String = FlxStringUtil.formatTime(FlxG.sound.music.length / 1000, true);
						timeTxt.text = '$tm / $ln';
					}
					updateTime();

					timeStepper.onValueChange = function()
					{
						curTime = timeStepper.value * 1000;
						for (i => time in cachedSectionTimes)
						{
							if(time <= curTime)
								currentSec = i;
							else break;
						}
						updateTime();
					};
					sectionStepper.onValueChange = function()
					{
						currentSec = Std.int(sectionStepper.value);
						curTime = cachedSectionTimes[currentSec] + 0.000001;
						updateTime();
					};

					var btn:PsychUIButton = new PsychUIButton(0, timeTxt.y + 30, 'Go To', function()
					{
						curSec = currentSec;
						FlxG.sound.music.time = FlxMath.bound(curTime, 0, FlxG.sound.music.length - 1);
						loadSection();
						state.close();
					});
					btn.cameras = state.cameras;
					btn.screenCenter(X);
					btn.x -= 60;
					state.add(btn);

					var btn:PsychUIButton = new PsychUIButton(0, btn.y, 'Cancel', state.close);
					btn.cameras = state.cameras;
					btn.screenCenter(X);
					btn.x += 60;
					state.add(btn);
				}
			));
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		btnY++;
		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Theme...', function()
		{
			if(!fileDialog.completed) return;
			upperBox.isMinimized = true;
			upperBox.bg.visible = false;

			openSubState(new BasePrompt(500, 260, 'Chart Editor Theme',
				function(state:BasePrompt)
				{
					var btn:PsychUIButton = new PsychUIButton(state.bg.x + state.bg.width - 40, state.bg.y, 'X', state.close, 40);
					btn.cameras = state.cameras;
					state.add(btn);

					var btnY = 320;
					var btn:PsychUIButton = new PsychUIButton(0, btnY, 'Light', changeTheme.bind(LIGHT));
					btn.screenCenter(X);
					btn.x -= 120;
					btn.cameras = state.cameras;
					state.add(btn);
			
					var btn:PsychUIButton = new PsychUIButton(0, btnY, 'Dark', changeTheme.bind(DARK));
					btn.screenCenter(X);
					btn.cameras = state.cameras;
					state.add(btn);
					
					var btn:PsychUIButton = new PsychUIButton(0, btnY, 'Default', changeTheme.bind(DEFAULT));
					btn.screenCenter(X);
					btn.cameras = state.cameras;
					btn.x += 120;
					state.add(btn);
			

					btnY += 60;
					var btn:PsychUIButton = new PsychUIButton(0, btnY, 'Custom', changeTheme.bind(CUSTOM));
					btn.screenCenter(X);
					btn.x -= 180;
					btn.cameras = state.cameras;
					state.add(btn);

					var customBgC:String = '303030';
					if(chartEditorSave.data.customBgColor != null)
						customBgC = chartEditorSave.data.customBgColor;

					var input:PsychUIInputText = new PsychUIInputText(0, btnY, 80, customBgC, 10);
					input.maxLength = 6;
					input.filterMode = ONLY_HEXADECIMAL;
					input.forceCase = UPPER_CASE;
					input.screenCenter(X);
					input.x -= 60;
					input.cameras = state.cameras;
					input.onChange = function(old:String, cur:String)
					{
						chartEditorSave.data.customBgColor = cur;
						changeTheme(CUSTOM);
					}

					var txt:FlxText = new FlxText(input.x, input.y - 15, 120, 'BG Color:');
					txt.cameras = state.cameras;
					state.add(txt);
					state.add(input);

					var customGridC:Array<String> = ['DFDFDF', 'BFBFBF'];
					if(chartEditorSave.data.customGridColors != null && chartEditorSave.data.customGridColors.length > 1)
						customGridC = chartEditorSave.data.customGridColors;

					var input:PsychUIInputText = new PsychUIInputText(0, btnY, 80, customGridC[0], 10);
					input.maxLength = 6;
					input.filterMode = ONLY_HEXADECIMAL;
					input.forceCase = UPPER_CASE;
					input.screenCenter(X);
					input.x += 60;
					input.cameras = state.cameras;
					input.onChange = function(old:String, cur:String)
					{
						chartEditorSave.data.customGridColors[0] = cur;
						changeTheme(CUSTOM);
					}

					var txt:FlxText = new FlxText(input.x, input.y - 15, 120, 'Grid Colors:');
					txt.cameras = state.cameras;
					state.add(txt);
					state.add(input);

					var input:PsychUIInputText = new PsychUIInputText(0, btnY + 30, 80, customGridC[1], 10);
					input.maxLength = 6;
					input.filterMode = ONLY_HEXADECIMAL;
					input.forceCase = UPPER_CASE;
					input.screenCenter(X);
					input.x += 60;
					input.cameras = state.cameras;
					input.onChange = function(old:String, cur:String)
					{
						chartEditorSave.data.customGridColors[1] = cur;
						changeTheme(CUSTOM);
					}
					state.add(input);

					var customGridOtherC:Array<String> = ['5F5F5F', '4A4A4A'];
					if(chartEditorSave.data.customNextGridColors != null && chartEditorSave.data.customNextGridColors.length > 1)
						customGridOtherC = chartEditorSave.data.customNextGridColors;

					var input:PsychUIInputText = new PsychUIInputText(0, btnY, 80, customGridOtherC[0], 10);
					input.maxLength = 6;
					input.filterMode = ONLY_HEXADECIMAL;
					input.forceCase = UPPER_CASE;
					input.screenCenter(X);
					input.x += 180;
					input.cameras = state.cameras;
					input.onChange = function(old:String, cur:String)
					{
						chartEditorSave.data.customNextGridColors[0] = cur;
						changeTheme(CUSTOM);
					}

					var txt:FlxText = new FlxText(input.x, input.y - 15, 120, 'Next Grid Colors:');
					txt.cameras = state.cameras;
					state.add(txt);
					state.add(input);

					var input:PsychUIInputText = new PsychUIInputText(0, btnY + 30, 80, customGridOtherC[1], 10);
					input.maxLength = 6;
					input.filterMode = ONLY_HEXADECIMAL;
					input.forceCase = UPPER_CASE;
					input.screenCenter(X);
					input.x += 180;
					input.cameras = state.cameras;
					input.onChange = function(old:String, cur:String)
					{
						chartEditorSave.data.customNextGridColors[1] = cur;
						changeTheme(CUSTOM);
					}
					state.add(input);
				}
			));
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);

		btnY += 20;
		var btn:PsychUIButton = new PsychUIButton(btnX, btnY, '  Reset UI Boxes', function()
		{
			mainBox.setPosition(mainBoxPosition.x, mainBoxPosition.y);
			infoBox.setPosition(infoBoxPosition.x, infoBoxPosition.y);
			npsBox.setPosition(npsBoxPosition.x, npsBoxPosition.y);
			lilBox.setPosition(lilBoxPosition.x, lilBoxPosition.y);
			UIEvent(PsychUIBox.DROP_EVENT, btn); //to force a save
		}, btnWid);
		btn.text.alignment = LEFT;
		tab_group.add(btn);
	}

	function updateChartData()
	{
		for (sec in PlayState.SONG.notes) sec.sectionNotes = [];
		notes.sort(byTime);

		events.sort(PlayState.sortByTime);
		PlayState.SONG.events = [];
		for (event in events)
			PlayState.SONG.events.push(event.songData);
	}

	var saver:ChartSaver;
	var saverTick:Float = 0;
	function saveChart(canQuickSave:Bool = true)
	{
		if(saver != null)
		{
			showOutput('Still saving, hold on...', true);
			return;
		}

		if(!canQuickSave || Song.chartPath == null || !Song.chartPath.toLowerCase().endsWith('.json'))
		{
			openSaveWindow();
			return;
		}
		startSave(Song.chartPath, ClientPrefs.data.chartSaveFormat == 'Compressed JSON' ? 'Compressed JSON' : 'JSON');
	}

	function openSaveWindow()
	{
		if(saver != null)
		{
			showOutput('Still saving, hold on...', true);
			return;
		}

		var path:String = Song.chartPath;
		if(path == null || path.length < 1)
		{
			var song:String = Paths.formatToSongPath(PlayState.SONG.song);
			var root:String = (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0) ? 'mods/${Mods.currentModDirectory}/' : 'mods/';
			path = '${root}data/$song/$song${Difficulty.getFilePath()}.json';
		}
		ClientPrefs.toggleVolumeKeys(false);
		openSubState(new ChartSaveWindow(path.replace('\\', '/'), startSave));
	}

	function startSave(path:String, format:String)
	{
		saver = new ChartSaver(path, format, chartSnapshot(), Song.chartPath, exportPack());
		saver.method = ClientPrefs.data.thrMethod;
		saver.level = ClientPrefs.data.thrLevel;
		saver.perFile = ClientPrefs.data.thrNotesPerFile;
		saver.filter = ClientPrefs.data.thrFilter;
		saver.bundle = ClientPrefs.data.thrBundleSplit;
		saver.start();
		saverTick = 0;
	}

	function chartSnapshot():Dynamic
	{
		updateChartData();
		var song:Dynamic = Reflect.copy(PlayState.SONG);
		var secs:Array<Dynamic> = [];
		for (sec in PlayState.SONG.notes)
		{
			var c:Dynamic = Reflect.copy(sec);
			c.sectionNotes = [];
			secs.push(c);
		}
		song.notes = secs;
		song.events = Json.parse(Json.stringify(PlayState.SONG.events));
		return song;
	}

	function checkSaver(elapsed:Float)
	{
		if(saver.done)
		{
			var s:ChartSaver = saver;
			saver = null;
			if(pack != null) pack.giveBack();
			if(s.error != null)
			{
				showOutput('Error on saving chart! ${s.error}', true);
				return;
			}

			var extra:String = '';
			if(s.thr != null)
			{
				extra = ' (${s.thr.levelUsed}, ${FlxStringUtil.formatBytes(s.thr.bytesOut)}';
				if(s.parts > 1) extra += ', ${s.parts} charts';
				extra += ')';
			}
			else if(Song.chartPath != s.path)
			{
				Song.chartPath = s.path;
				reloadNotesDropdowns();
			}
			showOutput('Chart saved successfully to: ${s.path}$extra');
			return;
		}

		saverTick -= elapsed;
		if(saverTick > 0) return;
		saverTick = 0.2;

		var p:Float = saver.progress();
		outputTxt.text = saver.text() + (p >= 0 ? ' ${Math.floor(p * 100)}%' : '');
		outputTxt.y = FlxG.height - outputTxt.height - 30;
		outputTxt.color = FlxColor.WHITE;
		outputAlpha = 4;
	}
	
	inline function getCurChartSection()
	{
		return PlayState.SONG.notes != null ? PlayState.SONG.notes[curSec] : null;
	}

	function updateNotesRGB()
	{
		PlayState.SONG.disableNoteRGB = noRGBCheckBox.checked;

		for (note in notes)
		{
			if(note == null || !note.loaded) continue;

			note.rgbShader.enabled = !noRGBCheckBox.checked;
			if(note.rgbShader.enabled)
			{
				var data = backend.NoteTypesConfig.loadNoteTypeData(note.noteType);
				if(data == null || data.length < 1) continue;

				for (line in data)
				{
					var prop:String = line.property.join('.');
					if(prop == 'rgbShader.enabled')
						note.rgbShader.enabled = line.value;
				}
			}
		}

		for (note in strumLineNotes)
			note.rgbShader.enabled = !noRGBCheckBox.checked;
	}

	function updateGridVisibility()
	{
		showLastGridButton.text.text = showPreviousSection	? '  Hide Last Section' :  '  Show Last Section';
		showNextGridButton.text.text = showNextSection		? '  Hide Next Section' :  '  Show Next Section';

		prevGridBg.visible = (curSec > 0 && showPreviousSection);
		nextGridBg.visible = (curSec < PlayState.SONG.notes.length - 1 && showNextSection);
		
		noteTypeLabelsButton.text.text = showNoteTypeLabels ? '  Hide Note Labels' : '  Show Note Labels';
		for (num => text in MetaNote.noteTypeTexts)
			text.visible = showNoteTypeLabels;
		softReloadNotes();
	}

	var adaptingTimes:Bool = false;
	function adaptNotesToNewTimes(oldTimes:Array<Float>)
	{
		undoActions = [];
		setSongPlaying(false);
		var gridLerp:Float = FlxMath.bound((scrollY + FlxG.height/2 - gridBg.y) / gridBg.height, 0.000001, 0.999999);
		notes.sort(byTime);
		adaptingTimes = true;
		_cacheSections();
		adaptingTimes = false;
		if(pack != null) pack.adapt(oldTimes, cachedSectionTimes);

		var noteSec:Int = 0;
		var oldNextSectionTime:Float = oldTimes[noteSec + 1];
		var oldCurSectionTime:Float = oldTimes[noteSec];
		var nextSectionTime:Float = cachedSectionTimes[noteSec + 1];
		var curSectionTime:Float = cachedSectionTimes[noteSec];

		for (num => note in notes)
		{
			if(note == null || note.strumTime <= 0) continue;

			while(noteSec + 2 < oldTimes.length && oldTimes[noteSec + 1] <= note.strumTime)
			{
				noteSec++;
				oldNextSectionTime = oldTimes[noteSec + 1];
				oldCurSectionTime = oldTimes[noteSec];
				nextSectionTime = cachedSectionTimes[noteSec + 1];
				curSectionTime = cachedSectionTimes[noteSec];

				if(noteSec + 1 >= cachedSectionTimes.length)
				{
					trace('failsafe, cancel early and delete notes after this');
					var changedSelected:Bool = false;
					for(i in num...notes.length)
					{
						var n = notes[num];
						if(n != null)
						{
							if(selectedNotes.contains(n))
							{
								selectedNotes.remove(n);
								changedSelected = true;
							}
							notes.remove(n);
							note.destroy();
						}
					}
					if(changedSelected) onSelectNote();
					loadSection();
					return;
				}
				//trace('changed section: $noteSec, $oldNextSectionTime, $oldCurSectionTime, $nextSectionTime, $curSectionTime');
			}

			var shouldBound:Bool = (note.strumTime >= oldCurSectionTime && note.strumTime < oldNextSectionTime);
			var strumTime:Float = note.strumTime;

			var ratio:Float = (nextSectionTime - curSectionTime) / (oldNextSectionTime - oldCurSectionTime);
			var adaptedStrumTime:Float = ((note.strumTime - oldCurSectionTime) * ratio) + curSectionTime;
			note.setStrumTime(adaptedStrumTime);
			if(shouldBound)
				note.setStrumTime(FlxMath.bound(note.strumTime, curSectionTime, nextSectionTime));

			positionNoteYOnTime(note, noteSec);
			note.updateSustainToStepCrochet(cachedSectionCrochets[noteSec] / 4);
		}
		
		for (event in events)
		{
			var secNum:Int = 0;
			for (time in cachedSectionTimes)
			{
				if(time > event.strumTime) break;
				secNum++;
			}
			positionNoteYOnTime(event, secNum);
		}
		
		var time:Float = FlxMath.remapToRange(gridLerp, 0, 1, cachedSectionTimes[curSec], cachedSectionTimes[curSec + 1]);
		if(Math.isNaN(time))
		{
			time = 0;
			curSec = 0;
		}
		
		if(FlxG.sound.music != null && time >= FlxG.sound.music.length)
		{
			time = FlxG.sound.music.length - 1;
			curSec = PlayState.SONG.notes.length - 1;
		}
		FlxG.sound.music.time = time;
		Conductor.songPosition = time;
		forceDataUpdate = true;
		loadSection();
	}

	public function UIEvent(id:String, sender:Dynamic)
	{
		//trace(id, sender);
		switch(id)
		{
			case PsychUIButton.CLICK_EVENT, PsychUIDropDownMenu.CLICK_EVENT:
				ignoreClickForThisFrame = true;

			case PsychUIBox.CLICK_EVENT:
				ignoreClickForThisFrame = true;
				if(sender == upperBox) updateUpperBoxBg();

			case PsychUIBox.MINIMIZE_EVENT:
				if(sender == upperBox)
				{
					upperBox.bg.visible = !upperBox.isMinimized;
					updateUpperBoxBg();
				}
				else if(sender == npsBox) chartEditorSave.data.npsBoxMin = npsBox.isMinimized;
				else if(sender == lilBox) chartEditorSave.data.lilBoxMin = lilBox.isMinimized;

			case PsychUIBox.DROP_EVENT:
				chartEditorSave.data.mainBoxPos = [mainBox.x, mainBox.y];
				chartEditorSave.data.infoBoxPos = [infoBox.x, infoBox.y];
				chartEditorSave.data.npsBoxPos = [npsBox.x, npsBox.y];
				chartEditorSave.data.lilBoxPos = [lilBox.x, lilBox.y];
		}
	}

	function updateUpperBoxBg()
	{
		if(upperBox.selectedTab != null)
		{
			var menu = upperBox.selectedTab.menu;
			upperBox.bg.x = upperBox.x + upperBox.selectedIndex * (upperBox.width/upperBox.tabs.length);
			upperBox.bg.setGraphicSize(menu.width, menu.height + 21);
			upperBox.bg.updateHitbox();
		}
	}

	function openEditorPlayState()
	{
		if(FlxG.sound.music == null)
		{
			showOutput('Load a valid song to preview!', true);
			return;
		}
		setSongPlaying(false);
		chartEditorSave.flush(); //just in case a random crash happens before loading

		var all:Array<MetaNote> = previewNotes();
		if(all == null)
		{
			showOutput('Too many notes for the preview, press Enter to playtest instead', true);
			return;
		}
		openSubState(new EditorPlayState(all, [vocals, opponentVocals]));
		upperBox.isMinimized = true;
		upperBox.visible = mainBox.visible = infoBox.visible = npsBox.visible = lilBox.visible = false;
	}

	function goToPlayState()
	{
		persistentUpdate = false;
		FlxG.mouse.visible = false;
		chartEditorSave.flush();

		setSongPlaying(false);
		updateChartData();
		checkInAll();
		keptPack = pack;
		keptSong = PlayState.SONG;
		var pk:NotePack = pack;
		StageData.loadDirectory(PlayState.SONG);
		notefield.Playfield.fromEditor(PlayState.SONG, b -> pk.feed(b));
		LoadingState.prepareToSong();
		LoadingState.loadAndSwitchState(new PlayState());
		ClientPrefs.toggleVolumeKeys(true);
	}
	
	override function openSubState(SubState:FlxSubState)
	{
		if(!persistentUpdate) setSongPlaying(false);
		super.openSubState(SubState);
	}

	override function closeSubState()
	{
		ClientPrefs.toggleVolumeKeys(true);
		super.closeSubState();
		if(previewExtra != null)
		{
			for (n in previewExtra) n.drop();
			previewExtra = null;
		}
		upperBox.isMinimized = true;
		upperBox.visible = mainBox.visible = infoBox.visible = true;
		npsBox.visible = chartEditorSave.data.npsGraph != false;
		lilBox.visible = chartEditorSave.data.lilChars != false;
		upperBox.bg.visible = false;
		updateAudioVolume();
	}

	override function destroy()
	{
		EditorFont.restore();
		Note.globalRgbShaders = [];
		backend.NoteTypesConfig.clearNoteTypesData();

		for (num => text in MetaNote.noteTypeTexts)
			text.destroy();

		MetaNote.noteTypeTexts = [];
		fileDialog.destroy();
		super.destroy();
	}

	function loadFileList(mainFolder:String, ?optionalList:String = null, ?fileTypes:Array<String> = null)
	{
		if(fileTypes == null) fileTypes = ['.json'];

		var fileList:Array<String> = [];
		if(optionalList != null)
		{
			for (file in Mods.mergeAllTextsNamed(optionalList))
			{
				file = file.trim();
				if(file.length > 0 && !fileList.contains(file))
					fileList.push(file);
			}
		}

		for (directory in Mods.directoriesWithFile(Paths.getSharedPath(), mainFolder))
		{
			for (file in FileSystem.readDirectory(directory))
			{
				var path = haxe.io.Path.join([directory, file.trim()]);
				if (!FileSystem.isDirectory(path) && !file.startsWith('readme.'))
				{
					for (fileType in fileTypes)
					{
						var fileToCheck:String = file.substr(0, file.length - fileType.length);
						if(fileToCheck.length > 0 && path.endsWith(fileType) && !fileList.contains(fileToCheck))
						{
							fileList.push(fileToCheck);
							break;
						}
					}
				}
			}
		}
		return fileList;
	}
	
	function loadCharacterFile(char:String):CharacterFile
	{
		if(char != null)
		{
			try
			{
				var path:String = Paths.getPath('characters/' + char + '.json', TEXT);
				#if MODS_ALLOWED
				var unparsedJson = File.getContent(path);
				#else
				var unparsedJson = Assets.getText(path);
				#end
				return cast Json.parse(unparsedJson);
			}
			catch (e:Dynamic) {}
		}
		return null;
	}
	
	var overwriteSavedSomething:Bool = false;
	function overwriteCheck(savePath:String, overwriteName:String, saveData:String, continueFunc:Void->Void = null, ?continueOnCancel:Bool = false)
	{
		if(FileSystem.exists(savePath))
		{
			openSubState(new Prompt('Overwrite: "$overwriteName"?', function()
			{
				overwriteSavedSomething = true;
				File.saveContent(savePath, saveData);
				if(continueFunc != null) continueFunc();
			},
			continueOnCancel ? (function() if(continueFunc != null) continueFunc()) : null));
		}
		else
		{
			overwriteSavedSomething = true;
			File.saveContent(savePath, saveData);
			if(continueFunc != null) continueFunc();
		}
	}

	// Undo/Redo stuff
	var undoActions:Array<UndoStruct> = [];
	var currentUndo:Int = 0;
	function addUndoAction(action:UndoAction, data:Dynamic)
	{
		function destroyFromArr(arr:Array<MetaNote>)
		{
			if(arr == null || arr.length < 1) return;

			for (note in arr)
				if(note != null)
					note.destroy();
		}

		//trace('pushed action: $action');
		if(currentUndo > 0) undoActions = undoActions.slice(currentUndo);
		currentUndo = 0;
		undoActions.insert(0, {action: action, data: data});
		while(undoActions.length > 15)
		{
			var lastAction:UndoStruct = undoActions.pop();
			if(lastAction != null)
			{
				switch(lastAction.action)
				{
					case DELETE_NOTE:
						destroyFromArr(lastAction.data.notes);
						destroyFromArr(lastAction.data.events);
					case MOVE_NOTE:
						destroyFromArr(lastAction.data.originalNotes);
						destroyFromArr(lastAction.data.originalEvents);
					default:
				}
			}
		}
	}

	function swapPack(action:UndoStruct)
	{
		if(action.data.pack == null) return;
		var old:NotePack = pack;
		pack = action.data.pack;
		action.data.pack = old;
		forceDataUpdate = true;
	}

	function undo()
	{
		if(isMovingNotes || currentUndo >= undoActions.length)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.4);
			return;
		}

		var action:UndoStruct = undoActions[currentUndo];
		switch(action.action)
		{
			case ADD_NOTE:
				actionRemoveNotes(action.data.notes, action.data.events);

			case DELETE_NOTE:
				swapPack(action);
				actionPushNotes(action.data.notes, action.data.events);

			case REPEAT_SECS | DELETE_SECS:
				swapRepeat(action.data);

			case MOVE_NOTE:
				actionRemoveNotes(action.data.movedNotes, action.data.movedEvents);
				actionPushNotes(action.data.originalNotes, action.data.originalEvents);
				onSelectNote();

			case SELECT_NOTE:
				resetSelectedNotes();
				selectedNotes = action.data.old;
				if(lockedEvents) selectedNotes = selectedNotes.filter((note:MetaNote) -> !note.isEvent);
				onSelectNote();
		}
		showOutput('Undo #${currentUndo+1}: ${action.action}');
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
		currentUndo++;
	}
	function redo()
	{
		if(isMovingNotes || currentUndo < 1)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.4);
			return;
		}

		currentUndo--;
		var action:UndoStruct = undoActions[currentUndo];
		switch(action.action)
		{
			case ADD_NOTE:
				actionPushNotes(action.data.notes, action.data.events);

			case DELETE_NOTE:
				swapPack(action);
				actionRemoveNotes(action.data.notes, action.data.events);

			case REPEAT_SECS | DELETE_SECS:
				swapRepeat(action.data);

			case MOVE_NOTE:
				actionRemoveNotes(action.data.originalNotes, action.data.originalEvents);
				actionPushNotes(action.data.movedNotes, action.data.movedEvents);
				onSelectNote();

			case SELECT_NOTE:
				resetSelectedNotes();
				selectedNotes = action.data.current;
				if(lockedEvents) selectedNotes = selectedNotes.filter((note:MetaNote) -> !note.isEvent);
				onSelectNote();
		}
		showOutput('Redo #${currentUndo+1}: ${action.action}');
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
	}

	function actionPushNotes(dataNotes:Array<MetaNote>, dataEvents:Array<EventMetaNote>)
	{
		resetSelectedNotes();
		if(dataNotes != null && dataNotes.length > 0)
		{
			var start:Int = notes.length;
			for (note in dataNotes)
			{
				if(note != null)
				{
					notes.push(note);
					selectedNotes.push(note);
					note.songData[0] = note.strumTime;
					note.songData[1] = note.chartNoteData;
				}
			}
			sortTail(start);
		}
		if(dataEvents != null && dataEvents.length > 0)
		{
			for (event in dataEvents)
			{
				if(event != null)
				{
					events.push(event);
					selectedNotes.push(event);
					event.songData[0] = event.strumTime;
				}
			}
			events.sort(PlayState.sortByTime);
		}
		softReloadNotes();
	}

	function actionRemoveNotes(dataNotes:Array<MetaNote>, dataEvents:Array<EventMetaNote>)
	{
		if(dataNotes != null && dataNotes.length > 0)
		{
			var gone:haxe.ds.ObjectMap<MetaNote, Bool> = new haxe.ds.ObjectMap();
			for (note in dataNotes)
			{
				if(note != null)
				{
					gone.set(note, true);

					if(note.exists && note.loaded)
					{
						note.colorTransform.redMultiplier = note.colorTransform.greenMultiplier = note.colorTransform.blueMultiplier = 1;
						if(note.animation.curAnim != null) note.animation.curAnim.curFrame = 0;
					}
				}

			}
			dropNotes(gone);
			if(selectedNotes.length > 0) selectedNotes = selectedNotes.filter(n -> !gone.exists(n));
		}
		if(dataEvents != null && dataEvents.length > 0)
		{
			for (event in dataEvents)
			{
				if(event != null)
				{
					trace(events.remove(event));
					selectedNotes.remove(event);

					if(event.exists && event.loaded)
					{
						event.colorTransform.redMultiplier = event.colorTransform.greenMultiplier = event.colorTransform.blueMultiplier = 1;
						if(event.animation.curAnim != null) event.animation.curAnim.curFrame = 0;
					}
				}
			}
		}
		softReloadNotes();
	}

	function actionReplaceNotes(oldNote:MetaNote, newNote:MetaNote)
	{
		for (act in undoActions)
		{
			for (field in Reflect.fields(act.data))
			{
				var fld:Array<MetaNote> = cast Reflect.field(act.data, field);
				if(fld != null && fld.length > 0)
					for (num => actNote in fld)
						if(actNote == oldNote)
							fld[num] = newNote;
			}
		}
	}

	// Ported from the old chart editor
	var wavData:Array<Array<Array<Float>>> = [[[0], [0]], [[0], [0]]];
	function updateWaveform() {
		#if (lime_cffi && !macro)
		if(curSec < 0 || curSec >= cachedSectionTimes.length || !waveformEnabled)
		{
			waveformSprite.visible = false;
			return;
		}

		waveformSprite.visible = true;
		waveformSprite.y = gridBg.y;
		var width:Int = Std.int(GRID_SIZE * GRID_COLUMNS_PER_PLAYER * GRID_PLAYERS);
		var height:Int = Std.int(gridBg.height);
		if(Std.int(waveformSprite.height) != height && waveformSprite.pixels != null)
		{
			waveformSprite.pixels.dispose();
			waveformSprite.pixels.disposeImage();
			waveformSprite.makeGraphic(width, height, 0x00FFFFFF);
		}
		waveformSprite.pixels.fillRect(new Rectangle(0, 0, width, height), 0x00FFFFFF);

		wavData[0][0].resize(0);
		wavData[0][1].resize(0);
		wavData[1][0].resize(0);
		wavData[1][1].resize(0);

		var sound:FlxSound = switch(waveformTarget)
		{
			case INST:
				FlxG.sound.music;
			case PLAYER:
				vocals;
			case OPPONENT:
				opponentVocals;
			default:
				null;
		}
		
		@:privateAccess
		if (sound != null && sound._sound != null && sound._sound.__buffer != null)
		{
			var bytes:Bytes = sound._sound.__buffer.data.toBytes();
			wavData = waveformData(sound._sound.__buffer, bytes, cachedSectionTimes[curSec] - Conductor.offset, cachedSectionTimes[curSec+1] - Conductor.offset, 1, wavData, height);
		}

		// Draws
		var gSize:Int = Std.int(GRID_SIZE * 8);
		var hSize:Int = Std.int(gSize / 2);
		var size:Float = 1;

		var leftLength:Int = (wavData[0][0].length > wavData[0][1].length ? wavData[0][0].length : wavData[0][1].length);
		var rightLength:Int = (wavData[1][0].length > wavData[1][1].length ? wavData[1][0].length : wavData[1][1].length);

		var length:Int = leftLength > rightLength ? leftLength : rightLength;

		for (index in 0...length)
		{
			var lmin:Float = FlxMath.bound(((index < wavData[0][0].length && index >= 0) ? wavData[0][0][index] : 0) * (gSize / 1.12), -hSize, hSize) / 2;
			var lmax:Float = FlxMath.bound(((index < wavData[0][1].length && index >= 0) ? wavData[0][1][index] : 0) * (gSize / 1.12), -hSize, hSize) / 2;

			var rmin:Float = FlxMath.bound(((index < wavData[1][0].length && index >= 0) ? wavData[1][0][index] : 0) * (gSize / 1.12), -hSize, hSize) / 2;
			var rmax:Float = FlxMath.bound(((index < wavData[1][1].length && index >= 0) ? wavData[1][1][index] : 0) * (gSize / 1.12), -hSize, hSize) / 2;

			waveformSprite.pixels.fillRect(new Rectangle(hSize - (lmin + rmin), index * size, (lmin + rmin) + (lmax + rmax), size), FlxColor.WHITE);
		}
		#else
		waveformSprite.visible = false;
		#end
	}

	function waveformData(buffer:AudioBuffer, bytes:Bytes, time:Float, endTime:Float, multiply:Float = 1, ?array:Array<Array<Array<Float>>>, ?steps:Float):Array<Array<Array<Float>>>
	{
		#if (lime_cffi && !macro)
		if (buffer == null || buffer.data == null) return [[[0], [0]], [[0], [0]]];

		var khz:Float = (buffer.sampleRate / 1000);
		var channels:Int = buffer.channels;

		var index:Int = Std.int(time * khz);

		var samples:Float = ((endTime - time) * khz);

		if (steps == null) steps = 1280;

		var samplesPerRow:Float = samples / steps;
		var samplesPerRowI:Int = Std.int(samplesPerRow);

		var gotIndex:Int = 0;

		var lmin:Float = 0;
		var lmax:Float = 0;

		var rmin:Float = 0;
		var rmax:Float = 0;

		var rows:Float = 0;

		var simpleSample:Bool = true;//samples > 17200;
		var v1:Bool = false;

		if (array == null) array = [[[0], [0]], [[0], [0]]];

		while (index < (bytes.length - 1)) {
			if (index >= 0) {
				var byte:Int = bytes.getUInt16(index * channels * 2);

				if (byte > 65535 / 2) byte -= 65535;

				var sample:Float = (byte / 65535);

				if (sample > 0)
					if (sample > lmax) lmax = sample;
				else if (sample < 0)
					if (sample < lmin) lmin = sample;

				if (channels >= 2) {
					byte = bytes.getUInt16((index * channels * 2) + 2);

					if (byte > 65535 / 2) byte -= 65535;

					sample = (byte / 65535);

					if (sample > 0) {
						if (sample > rmax) rmax = sample;
					} else if (sample < 0) {
						if (sample < rmin) rmin = sample;
					}
				}
			}

			v1 = samplesPerRowI > 0 ? (index % samplesPerRowI == 0) : false;
			while (simpleSample ? v1 : rows >= samplesPerRow) {
				v1 = false;
				rows -= samplesPerRow;

				gotIndex++;

				var lRMin:Float = Math.abs(lmin) * multiply;
				var lRMax:Float = lmax * multiply;

				var rRMin:Float = Math.abs(rmin) * multiply;
				var rRMax:Float = rmax * multiply;

				if (gotIndex > array[0][0].length) array[0][0].push(lRMin);
					else array[0][0][gotIndex - 1] = array[0][0][gotIndex - 1] + lRMin;

				if (gotIndex > array[0][1].length) array[0][1].push(lRMax);
					else array[0][1][gotIndex - 1] = array[0][1][gotIndex - 1] + lRMax;

				if (channels >= 2)
				{
					if (gotIndex > array[1][0].length) array[1][0].push(rRMin);
						else array[1][0][gotIndex - 1] = array[1][0][gotIndex - 1] + rRMin;

					if (gotIndex > array[1][1].length) array[1][1].push(rRMax);
						else array[1][1][gotIndex - 1] = array[1][1][gotIndex - 1] + rRMax;
				}
				else
				{
					if (gotIndex > array[1][0].length) array[1][0].push(lRMin);
						else array[1][0][gotIndex - 1] = array[1][0][gotIndex - 1] + lRMin;

					if (gotIndex > array[1][1].length) array[1][1].push(lRMax);
						else array[1][1][gotIndex - 1] = array[1][1][gotIndex - 1] + lRMax;
				}

				lmin = 0;
				lmax = 0;

				rmin = 0;
				rmax = 0;
			}

			index++;
			rows++;
			if(gotIndex > steps) break;
		}

		return array;
		#else
		return [[[0], [0]], [[0], [0]]];
		#end
	}
}
