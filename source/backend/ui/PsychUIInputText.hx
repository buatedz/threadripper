package backend.ui;

import flixel.FlxObject;
import flixel.input.keyboard.FlxKey;
import flixel.util.FlxDestroyUtil;
import flash.events.KeyboardEvent;
import lime.system.Clipboard;

enum abstract AccentCode(Int) from Int from UInt to Int to UInt
{
	var NONE = -1;
	var GRAVE = 0;
	var ACUTE = 1;
	var CIRCUMFLEX = 2;
	var TILDE = 3;
}

enum abstract FilterMode(Int) from Int from UInt to Int to UInt
{
	var NO_FILTER:Int = 0;
	var ONLY_ALPHA:Int = 1;
	var ONLY_NUMERIC:Int = 2;
	var ONLY_ALPHANUMERIC:Int = 3;
	var ONLY_HEXADECIMAL:Int = 4;
	var CUSTOM_FILTER:Int = 5;
}

enum abstract CaseMode(Int) from Int from UInt to Int to UInt
{
	var ALL_CASES:Int = 0;
	var UPPER_CASE:Int = 1;
	var LOWER_CASE:Int = 2;
}

class PsychUIInputText extends FlxSpriteGroup
{
	public static final CHANGE_EVENT = "inputtext_change";

	static final KEY_TILDE = 126;
	static final KEY_ACUTE = 180;

	public static var focusOn(default, set):PsychUIInputText = null;

	public var name:String;
	public var bg:FlxSprite;
	public var behindText:FlxSprite;
	public var selection:FlxSprite;
	public var textObj:FlxText;
	public var caret:FlxSprite;
	public var onChange:String->String->Void;

	public var fieldWidth(default, set):Int = 0;
	public var maxLength(default, set):Int = 0;
	public var passwordMask(default, set):Bool = false;
	public var text(default, set):String = null;
	
	public var forceCase(default, set):CaseMode = ALL_CASES;
	public var filterMode(default, set):FilterMode = NO_FILTER;
	public var customFilterPattern(default, set):EReg;

	public var selectedFormat:FlxTextFormat = new FlxTextFormat(FlxColor.WHITE);

	public function new(x:Float = 0, y:Float = 0, wid:Int = 100, ?text:String = '', size:Int = 8)
	{
		super(x, y);
		wid = Std.int(Math.max(3, wid));
		this.bg = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		this.behindText = new FlxSprite(1, 1).makeGraphic(1, 1, FlxColor.WHITE);
		this.selection = new FlxSprite().makeGraphic(1, 1, FlxColor.WHITE);
		this.textObj = new FlxText(1, 1, Math.max(1, wid - 2), '', size);
		this.caret = new FlxSprite().makeGraphic(1, 1, FlxColor.WHITE);
		add(this.bg);
		add(this.behindText);
		add(this.selection);
		add(this.textObj);
		add(this.caret);

		this.textObj.color = FlxColor.BLACK;
		this.textObj.textField.selectable = false;
		this.textObj.textField.wordWrap = false;
		this.textObj.textField.multiline = false;
		this.selection.color = FlxColor.BLUE;

		@:bypassAccessor fieldWidth = wid;
		setGraphicSize(wid + 2, this.textObj.height + 2);
		updateHitbox();
		this.text = text;

		if (FlxG.stage != null)
			FlxG.stage.addEventListener(KeyboardEvent.KEY_DOWN, onKeyDown);
	}
	
	public var selectIndex:Int = -1;
	public var caretIndex(default, set):Int = -1;
	var _caretTime:Float = 0;

	var _nextAccent:AccentCode = NONE;
	public var inInsertMode:Bool = false;
	function onKeyDown(e:KeyboardEvent)
	{
		if (focusOn != this || e == null || text == null) return;
		caretIndex = caretIndex;
		if (selectIndex < -1 || selectIndex > text.length) selectIndex = -1;

		var keyCode:Int = e.keyCode;
		var charCode:Int = e.charCode;
		var flxKey:FlxKey = cast keyCode;

		// Fix missing cedilla
		switch(keyCode)
		{
			case 231: //ç and Ç
				charCode = e.shiftKey ? 0xC7 : 0xE7;
		}

		// Control key actions
		if(e.controlKey)
		{
			switch(flxKey)
			{
				case A: // select all text
					selectIndex = 0;
					caretIndex = text.length;

				case X, C: // copy/cut selected text
					if (selectIndex >= 0 && selectIndex != caretIndex)
					{
						var start:Int = Std.int(Math.min(selectIndex, caretIndex));
						var end:Int = Std.int(Math.max(selectIndex, caretIndex));
						Clipboard.text = text.substring(start, end);
						if (flxKey == X) deleteSelection();
					}

				case V: // paste filtered text, respecting selection and maxLength
					var clipboardText:String = Clipboard.text;
					if (clipboardText == null || clipboardText.length == 0) return;
					var lastText:String = text;
					var start:Int = caretIndex;
					var end:Int = caretIndex;
					if (selectIndex >= 0 && selectIndex != caretIndex)
					{
						start = Std.int(Math.min(selectIndex, caretIndex));
						end = Std.int(Math.max(selectIndex, caretIndex));
					}
					start = Std.int(Math.max(0, Math.min(text.length, start)));
					end = Std.int(Math.max(start, Math.min(text.length, end)));
					var insertion:String = filter(clipboardText);
					var remaining:Int = maxLength > 0 ? maxLength - (text.length - (end - start)) : insertion.length;
					if (maxLength > 0) insertion = insertion.substr(0, Std.int(Math.max(0, remaining)));
					if (insertion.length == 0 && start == end) return;
					text = text.substring(0, start) + insertion + text.substring(end);
					caretIndex = start + insertion.length;
					selectIndex = -1;
					if (lastText != text) notifyChange(lastText);

				case BACKSPACE:
					if (selectIndex >= 0 && selectIndex != caretIndex)
						deleteSelection();
					else if (caretIndex > 0)
					{
						var lastText:String = text;
						var start:Int = caretIndex;
						while (start > 0 && text.charAt(start - 1) == ' ') start--;
						while (start > 0 && text.charAt(start - 1) != ' ') start--;
						text = text.substring(0, start) + text.substring(caretIndex);
						caretIndex = start;
						selectIndex = -1;
						_nextAccent = NONE;
						if (lastText != text) notifyChange(lastText);
					}

				case DELETE:
					if (selectIndex >= 0 && selectIndex != caretIndex)
						deleteSelection();
					else if (caretIndex < text.length)
					{
						var lastText:String = text;
						var end:Int = caretIndex;
						while (end < text.length && text.charAt(end) == ' ') end++;
						while (end < text.length && text.charAt(end) != ' ') end++;
						text = text.substring(0, caretIndex) + text.substring(end);
						selectIndex = -1;
						if (lastText != text) notifyChange(lastText);
					}

				case LEFT:
					if(caretIndex > 0)
					{
						do
						{
							caretIndex--;
							var a:String = text.substr(caretIndex-1, 1);
							var b:String = text.substr(caretIndex, 1);
							//trace(a, b);
							if(a == ' ' && b != ' ') break;
						}
						while(caretIndex > 0);
					}

				case RIGHT:
					if(caretIndex < text.length)
					{
						do
						{
							caretIndex++;
							var a:String = text.substr(caretIndex-1, 1);
							var b:String = text.substr(caretIndex, 1);
							//trace(a, b);
							if(a != ' ' && b == ' ') break;
						}
						while(caretIndex < text.length);
					}

				default:
			}
			updateCaret();
			return;
		}

		static final ignored:Array<FlxKey> = [SHIFT, CONTROL, ESCAPE];
		if(ignored.contains(flxKey)) return;

		var lastAccent = _nextAccent;
		switch(keyCode)
		{
			case KEY_TILDE:
				_nextAccent = !e.shiftKey ? TILDE : CIRCUMFLEX;
				if(lastAccent == NONE) return;
			case KEY_ACUTE:
				_nextAccent = !e.shiftKey ? ACUTE : GRAVE;
				if(lastAccent == NONE) return;
			default:
				lastAccent = NONE;
		}

		//trace(keyCode, charCode, flxKey);
		switch(flxKey)
		{
			case LEFT: //move caret to left
				if(!FlxG.keys.pressed.SHIFT) selectIndex = -1;
				else if(selectIndex == -1) selectIndex = caretIndex;
				caretIndex = Std.int(Math.max(0, caretIndex - 1));

			case RIGHT: //move caret to right
				if(!FlxG.keys.pressed.SHIFT) selectIndex = -1;
				else if(selectIndex == -1) selectIndex = caretIndex;
				caretIndex = Std.int(Math.min(text.length, caretIndex + 1));

			case HOME: //move caret to the begin
				if(!FlxG.keys.pressed.SHIFT) selectIndex = -1;
				else if(selectIndex == -1) selectIndex = caretIndex;
				caretIndex = 0;

			case END: //move caret to the end
				if(!FlxG.keys.pressed.SHIFT) selectIndex = -1;
				else if(selectIndex == -1) selectIndex = caretIndex;
				caretIndex = text.length;

			case INSERT: //change to insert mode
				inInsertMode = !inInsertMode;

			case BACKSPACE: //Delete letter to the left of caret
				if (selectIndex > -1 && selectIndex != caretIndex)
					deleteSelection();
				else
				{
					var lastText:String = text;
					var index:Int = Std.int(Math.max(0, Math.min(text.length, caretIndex)));
					if (index <= 0) return;

					// set_text() clamps the caret when the string gets shorter,
					// so restore the intended position after changing the text.
					text = text.substring(0, index - 1) + text.substring(index);
					caretIndex = index - 1;
					selectIndex = -1;
					if (lastText != text) notifyChange(lastText);
				}
				_nextAccent = NONE;

			case DELETE: //Delete letter to the right of caret
				if(selectIndex > -1 && selectIndex != caretIndex)
				{
					deleteSelection();
					updateCaret();
					return;
				}

				if(caretIndex >= text.length) return;

				var lastText = text;
				if(caretIndex < 1)
					text = text.substr(1);
				else
					text = text.substring(0, caretIndex) + text.substring(caretIndex+1);

				if(caretIndex >= text.length) caretIndex = text.length;
				
				selectIndex = -1;
				if (lastText != text) notifyChange(lastText);
			
			case SPACE: //space or last accent pressed
				if(_nextAccent != NONE) _typeLetter(getAccentCharCode(_nextAccent));
				else _typeLetter(charCode);
				_nextAccent = NONE;

			case A, O: //these support all accents
				var grave:Int = 0x0;
				var capital:Int = 0x0;
				switch(flxKey)
				{
					case A:
						grave = 0xC0;
						capital = 0x41;
					case O:
						grave = 0xD2;
						capital = 0x4f;
					default:
				}
				if(_nextAccent != NONE)
					charCode += grave - capital + _nextAccent;

				_typeLetter(charCode);
				_nextAccent = NONE;

			case E, I, U: //these support grave, acute and circumflex
				var grave:Int = 0x0;
				var capital:Int = 0x0;
				switch(flxKey)
				{
					case E:
						grave = 0xC8;
						capital = 0x45;
					case I:
						grave = 0xCC;
						capital = 0x49;
					case U:
						grave = 0xD9;
						capital = 0x55;
					default:
				}
				if(_nextAccent == GRAVE || _nextAccent == ACUTE || _nextAccent == CIRCUMFLEX) //Supported accents
					charCode += grave - capital + _nextAccent;
				else if(_nextAccent == TILDE) //Unsupported accent
					_typeLetter(getAccentCharCode(_nextAccent));

				_typeLetter(charCode);
				_nextAccent = NONE;

			case N: //it only supports tilde
				if(_nextAccent == TILDE)
					charCode += 0xD1 - 0x4E;
				else
					_typeLetter(getAccentCharCode(_nextAccent));

				_typeLetter(charCode);
				_nextAccent = NONE;

			case ESCAPE:
				focusOn = null;

			case ENTER:
				onPressEnter(e);

			default:
				if(charCode < 1)
					if((charCode = getAccentCharCode(_nextAccent)) < 1)
						return;

				if(lastAccent != NONE) _typeLetter(getAccentCharCode(lastAccent));
				else if(_nextAccent != NONE) _typeLetter(getAccentCharCode(_nextAccent));
				_typeLetter(charCode);
				_nextAccent = NONE;
		}
		updateCaret();
	}

	public dynamic function onPressEnter(e:KeyboardEvent)
		focusOn = null;

	public var unfocus:Void->Void;
	public static function set_focusOn(v:PsychUIInputText)
	{
		if (focusOn != null && focusOn != v)
		{
			var previous:PsychUIInputText = focusOn;
			if (previous.exists && previous.unfocus != null) previous.unfocus();
			if (previous.exists) previous.resetCaret();
		}
		if (v != null && !v.exists) v = null;
		return (focusOn = v);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if(FlxG.mouse.justPressed)
		{
			if(FlxG.mouse.overlaps(behindText, camera))
			{
				if(!FlxG.keys.pressed.SHIFT) selectIndex = -1;
				else if(selectIndex == -1) selectIndex = caretIndex;
				focusOn = this;
				caretIndex = 0;
				var lastBound:Float = 0;
				var textObjX:Float = textObj.getScreenPosition(camera).x;
				var mousePosX:Float = FlxG.mouse.getScreenPosition(camera).x;
				var txtX:Float = textObjX - textObj.textField.scrollH;

				for (i => bound in _boundaries)
				{
					if(mousePosX >= txtX + (bound - lastBound)/2)
					{
						caretIndex = i+1;
						txtX += bound - lastBound;
						lastBound = bound;
					}
					else break;
				}
				updateCaret();
			}
			else if(focusOn == this)
				focusOn = null;

			//trace('changed focus to: ' + this);
		}

		if(focusOn == this)
		{
			_caretTime = (_caretTime + elapsed) % 1;
			if(textObj != null && textObj.exists)
			{
				var drewSelection:Bool = false;
				if(selection != null && selection.exists)
				{
					if(selectIndex != -1 && selectIndex != caretIndex)
					{
						selection.visible = true;
						drewSelection = true;
					}
					else selection.visible = false;
				}
	
				if(caret != null && caret.exists)
				{
					if(!drewSelection && _caretTime < 0.5 && caret.x >= textObj.x)
					{
						caret.visible = true;
						caret.color = textObj.color;
					}
					else caret.visible = false;
				}
			}
		}
		else
		{
			_caretTime = 0;
			inInsertMode = false;
			if(selection != null && selection.exists) selection.visible = false;
			if(caret != null && caret.exists) caret.visible = false;
		}
	}

	public function resetCaret()
	{
		selectIndex = -1;
		caretIndex = 0;
		updateCaret();
	}

	public function updateCaret()
	{
		if (textObj == null || !textObj.exists || textObj.textField == null) return;
		if (_boundaries == null) _boundaries = [];
		if (text == null) text = '';
		caretIndex = Std.int(Math.max(0, Math.min(text.length, caretIndex)));
		if (selectIndex < -1 || selectIndex > text.length) selectIndex = -1;

		var textField = textObj.textField;
		textField.setSelection(caretIndex, caretIndex);
		_caretTime = 0;
		var baseX:Float = textObj.x + 1 - textField.scrollH;
		var caretX:Float = baseX;
		if (caretIndex > 0 && _boundaries.length > 0)
			caretX += _boundaries[Std.int(Math.min(_boundaries.length - 1, caretIndex - 1))];

		if (caret != null && caret.exists)
		{
			caret.y = textObj.y + 2;
			caret.x = caretX;
		}

		if (selection != null && selection.exists)
		{
			var anchorX:Float = baseX;
			if (selectIndex > 0 && _boundaries.length > 0)
				anchorX += _boundaries[Std.int(Math.min(_boundaries.length - 1, selectIndex - 1))];
			var left:Float = Math.min(anchorX, caretX);
			var right:Float = Math.max(anchorX, caretX);
			var minX:Float = textObj.x;
			var maxX:Float = textObj.x + textObj.width;
			left = Math.max(minX, Math.min(maxX, left));
			right = Math.max(left, Math.min(maxX, right));
			selection.x = left;
			selection.y = textObj.y + 2;
			selection.scale.x = Math.max(0, right - left);
			selection.scale.y = Math.max(0, textField.textHeight);
			selection.updateHitbox();
		}

		if (text.length > 0 && textObj != null && textObj.exists)
		{
			textObj.removeFormat(selectedFormat);
			if (selectIndex >= 0 && selectIndex != caretIndex)
				textObj.addFormat(selectedFormat, Std.int(Math.min(caretIndex, selectIndex)), Std.int(Math.max(caretIndex, selectIndex)));
		}
		else if (textObj != null && textObj.exists) textObj.removeFormat(selectedFormat);
	}

	function deleteSelection()
	{
		if (text == null || selectIndex < 0 || selectIndex == caretIndex) return;
		var lastText:String = text;
		var start:Int = Std.int(Math.max(0, Math.min(text.length, Math.min(selectIndex, caretIndex))));
		var end:Int = Std.int(Math.max(start, Math.min(text.length, Math.max(selectIndex, caretIndex))));
		text = text.substring(0, start) + text.substring(end);
		caretIndex = start;
		selectIndex = -1;
		if (lastText != text) notifyChange(lastText);
	}

	inline function notifyChange(previousText:String):Void
	{
		if (previousText == text) return;
		if (onChange != null) onChange(previousText, text);
		if (broadcastInputTextEvent) PsychUIEventHandler.event(CHANGE_EVENT, this);
	}

	override public function destroy()
	{
		if (focusOn == this) focusOn = null;
		if (FlxG.stage != null) FlxG.stage.removeEventListener(KeyboardEvent.KEY_DOWN, onKeyDown);
		_boundaries = null;
		super.destroy();
	}

	function set_caretIndex(v:Int)
	{
		var length:Int = text == null ? 0 : text.length;
		v = Std.int(Math.max(0, Math.min(length, v)));
		caretIndex = v;
		return v;
	}

	override public function setGraphicSize(width:Float = 0, height:Float = 0)
	{
		super.setGraphicSize(width, height);
		if (bg != null && bg.exists) bg.setGraphicSize(Math.max(1, width), Math.max(1, height));
		if (behindText != null && behindText.exists) behindText.setGraphicSize(Math.max(1, width - 2), Math.max(1, height - 2));
		if(textObj != null && textObj.exists)
		{
			textObj.scale.x = 1;
			textObj.scale.y = 1;
			if(caret != null && caret.exists) caret.setGraphicSize(1, textObj.height - 4);
		}
	}
	
	override public function updateHitbox()
	{
		super.updateHitbox();
		if (bg != null && bg.exists) bg.updateHitbox();
		if (behindText != null && behindText.exists) behindText.updateHitbox();
		if(textObj != null && textObj.exists)
		{
			textObj.updateHitbox();
			if(caret != null && caret.exists) caret.updateHitbox();
		}
	}

	function set_fieldWidth(v:Int)
	{
		v = Std.int(Math.max(1, v));
		if (textObj != null && textObj.exists)
		{
			textObj.fieldWidth = Math.max(1, v - 2);
			textObj.textField.selectable = false;
			textObj.textField.wordWrap = false;
			textObj.textField.multiline = false;
		}
		return (fieldWidth = v);
	}

	function set_maxLength(v:Int)
	{
		v = Std.int(Math.max(0, v));
		var lastText:String = text;
		maxLength = v;
		if (v > 0 && text != null && text.length > v) text = text.substr(0, v);
		if (text != lastText) notifyChange(lastText);
		return v;
	}

	function set_passwordMask(v:Bool)
	{
		passwordMask = v;
		text = text;
		return passwordMask;
	}

	var _boundaries:Array<Float> = [];
	function set_text(v:String)
	{
		if (v == null) v = '';
		v = filter(v);
		if (maxLength > 0 && v.length > maxLength) v = v.substr(0, maxLength);
		if (_boundaries == null) _boundaries = [];
		_boundaries.resize(0);

		if (textObj != null && textObj.exists)
		{
			textObj.text = '';
			if (v.length > 0)
			{
				for (i in 0...v.length)
				{
					var toPrint:String = v.charAt(i);
					if (toPrint == '\n') toPrint = ' ';
					textObj.textField.appendText(passwordMask ? '*' : toPrint);
					_boundaries.push(textObj.textField.textWidth);
				}
			}
		}
		text = v;
		caretIndex = Std.int(Math.min(caretIndex < 0 ? 0 : caretIndex, v.length));
		if (selectIndex > v.length) selectIndex = -1;
		updateCaret();
		return v;
	}

	public static function getAccentCharCode(accent:AccentCode)
	{
		switch(accent)
		{
			case TILDE:
				return 0x7E;
			case CIRCUMFLEX:
				return 0x5E;
			case ACUTE:
				return 0xB4;
			case GRAVE:
				return 0x60;
			default:
				return 0x0;
		}
	}

	public var broadcastInputTextEvent:Bool = true;
	function _typeLetter(charCode:Int)
	{
		if (charCode < 1 || text == null) return;
		caretIndex = caretIndex;
		var start:Int = caretIndex;
		var end:Int = caretIndex;
		if (selectIndex >= 0 && selectIndex != caretIndex)
		{
			start = Std.int(Math.min(selectIndex, caretIndex));
			end = Std.int(Math.max(selectIndex, caretIndex));
		}
		var letter:String = filter(String.fromCharCode(charCode));
		if (letter.length == 0) return;
		var lastText:String = text;
		var baseLength:Int = text.length - (end - start);
		if (maxLength > 0)
			letter = letter.substr(0, Std.int(Math.max(0, maxLength - baseLength)));
		if (letter.length == 0 && start == end) return;
		if (inInsertMode && start == end && start < text.length && letter.length > 0)
			end = Std.int(Math.min(text.length, start + letter.length));
		text = text.substring(0, start) + letter + text.substring(end);
		caretIndex = start + letter.length;
		selectIndex = -1;
		_caretTime = 0;
		if (lastText != text) notifyChange(lastText);
	}

	// from FlxInputText
	function set_forceCase(v:CaseMode)
	{
		forceCase = v;
		text = filter(text);
		return forceCase;
	}

	function set_filterMode(v:FilterMode)
	{
		filterMode = v;
		text = filter(text);
		return filterMode;
	}

	function set_customFilterPattern(cfp:EReg)
	{
		customFilterPattern = cfp;
		filterMode = cfp == null ? NO_FILTER : CUSTOM_FILTER;
		text = text;
		return customFilterPattern;
	}
	
	private function filter(value:String):String
	{
		if (value == null) value = '';
		if (forceCase == UPPER_CASE) value = value.toUpperCase();
		else if (forceCase == LOWER_CASE) value = value.toLowerCase();

		if (filterMode == NO_FILTER) return value;
		var pattern:EReg = null;
		switch (filterMode)
		{
			case ONLY_ALPHA: pattern = ~/[^a-zA-Z]/g;
			case ONLY_NUMERIC: pattern = ~/[^0-9]/g;
			case ONLY_ALPHANUMERIC: pattern = ~/[^a-zA-Z0-9]/g;
			case ONLY_HEXADECIMAL: pattern = ~/[^a-fA-F0-9]/g;
			case CUSTOM_FILTER: pattern = customFilterPattern;
			default: return value;
		}
		return pattern == null ? value : pattern.replace(value, '');
	}

}
