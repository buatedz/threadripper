package states.editors.content;

import lime.ui.FileDialog;
import notefield.chart.ThrWriter;
import states.editors.content.Prompt.BasePrompt;

class ChartSaveWindow extends BasePrompt
{
    public static var FORMATS:Array<String> = ['JSON', 'Compressed JSON', '.thr'];
    static inline var WID:Int = 520;

    var onSave:String->String->Void;
    var startPath:String;
    var format:String = 'JSON';
    var busy:Bool = false;

    var closeBtn:PsychUIButton;
    var fmtTxt:FlxText;
    var fmtBtns:Array<PsychUIButton> = [];
    var thrTxt:FlxText;
    var lbls:Array<FlxText> = [];
    var drops:Array<PsychUIDropDownMenu> = [];
    var filterCheck:PsychUICheckBox;
    var bundleCheck:PsychUICheckBox;
    var pathTxt:FlxText;
    var pathInput:PsychUIInputText;
    var saveBtn:PsychUIButton;
    var explorerBtn:PsychUIButton;

    public function new( path:String, onSave:String->String->Void )
    {
        super( WID, 350, 'Save Chart' );
        this.startPath = path;
        this.onSave = onSave;
        if( FORMATS.contains( ClientPrefs.data.chartSaveFormat ) )
            format = ClientPrefs.data.chartSaveFormat;
    }

    override function create( )
    {
        super.create( );

        closeBtn = new PsychUIButton( 0, 0, 'X', close, 40 );
        fmtTxt = label( 'Format', true );
        for (f in FORMATS)
        {
            var btn:PsychUIButton = new PsychUIButton( 0, 0, f, pick.bind( f ), 156 );
            fmtBtns.push( btn );
            put( btn );
        }

        thrTxt = label( '.thr Options', true );
        for (l in ['Method', 'Level', 'Notes per file'])
            lbls.push( label( l ) );

        filterCheck = new PsychUICheckBox( 0, 0, 'Filter notes (smaller file)', 200, function( )
        {
            ClientPrefs.data.thrFilter = filterCheck.checked;
        } );
        filterCheck.checked = ClientPrefs.data.thrFilter;
        put( filterCheck );

        bundleCheck = new PsychUICheckBox( 0, 0, 'All split charts in one .thr', 200, function( )
        {
            ClientPrefs.data.thrBundleSplit = bundleCheck.checked;
        } );
        bundleCheck.checked = ClientPrefs.data.thrBundleSplit;
        put( bundleCheck );

        pathTxt = label( 'Save to path', true );
        pathInput = new PsychUIInputText( 0, 0, 396, fixExt( startPath ), 8 );
        put( pathInput );
        saveBtn = new PsychUIButton( 0, 0, 'Save', function( )save( pathInput.text ), 80 );
        saveBtn.normalStyle.bgColor = 0xFF7CDB86;
        put( saveBtn );
        explorerBtn = new PsychUIButton( 0, 0, 'Save in File Explorer', browse, WID - 36 );
        put( explorerBtn );
        put( closeBtn );

        // added last so the lists open over everything
        var lists:Array<Array<String>> = [ThrWriter.METHODS, ThrWriter.LEVELS, ThrWriter.NOTES_PER_FILE];
        var cur:Array<String> = [
            ClientPrefs.data.thrMethod,
            ClientPrefs.data.thrLevel,
            ClientPrefs.data.thrNotesPerFile
        ];
        for (i in 0...3)
        {
            var dd:PsychUIDropDownMenu = new PsychUIDropDownMenu( 0, 0, lists[i], function( id:Int, v:String )
            {
                switch( i )
                {
                    case 0:
                        ClientPrefs.data.thrMethod = v;
                    case 1:
                        ClientPrefs.data.thrLevel = v;
                    case 2:
                        ClientPrefs.data.thrNotesPerFile = v;
                }
            }, 140 );
            dd.selectedLabel = lists[i].contains( cur[i] ) ? cur[i] : lists[i][0];
            drops.push( dd );
        }
        for (i in 0...3)
            put( drops[2 - i] );

        layout( );
    }

    function label( s:String, head:Bool = false ):FlxText
    {
        var txt:FlxText = new FlxText( 0, 0, 200, s, head ? 10 : 8 );
        if( head )
            txt.color = 0xFFFFD84A;
        put( txt );
        return txt;
    }

    inline function put( obj:FlxSprite )
    {
        obj.cameras = cameras;
        add( obj );
    }

    function layout( )
    {
        var thr:Bool = format == '.thr';
        bg.scale.set( WID, thr ? 350 : 190 );
        bg.updateHitbox( );
        bg.screenCenter( );

        var x:Float = bg.x + 18;
        var t:Float = bg.y;
        titleText.y = t + 10;
        closeBtn.setPosition( bg.x + bg.width - 40, t );

        fmtTxt.setPosition( x, t + 44 );
        for (i => btn in fmtBtns)
        {
            btn.setPosition( x + i * 164, t + 64 );
            btn.normalStyle.bgColor = FORMATS[i] == format ? 0xFF4FA3FF : 0xFFAAAAAA;
            btn.forceCheckNext = true;
        }

        var stuff:Array<FlxSprite> = [thrTxt, filterCheck, bundleCheck];
        for (l in lbls)
            stuff.push( l );
        for (d in drops)
            stuff.push( d );
        for (obj in stuff)
            obj.visible = obj.active = thr;

        thrTxt.setPosition( x, t + 98 );
        for (i in 0...3)
        {
            lbls[i].setPosition( x + 12, t + 124 + i * 28 );
            drops[i].setPosition( x + 150, t + 120 + i * 28 );
        }
        filterCheck.setPosition( x + 12, t + 210 );
        bundleCheck.setPosition( x + 12, t + 236 );

        var y:Float = thr ? t + 268 : t + 100;
        pathTxt.setPosition( x, y );
        pathInput.setPosition( x, y + 22 );
        saveBtn.setPosition( x + WID - 36 - 80, y + 22 );
        explorerBtn.setPosition( x, y + 52 );
    }

    function pick( f:String )
    {
        if( format == f )
            return;
        format = f;
        pathInput.text = fixExt( pathInput.text );
        layout( );
    }

    function fixExt( p:String ):String
    {
        p = p.trim( );
        var low:String = p.toLowerCase( );
        if( low.endsWith( '.json' ) || low.endsWith( '.thr' ) )
            p = p.substr( 0, p.lastIndexOf( '.' ) );
        if( p.length < 1 )
            return p;
        return p + (format == '.thr' ? '.thr' : '.json');
    }

    function save( p:String )
    {
        p = fixExt( p.replace( '\\', '/' ) );
        if( p.length < 1 )
        {
            FlxG.sound.play( Paths.sound( 'cancelMenu' ), 0.6 );
            return;
        }
        ClientPrefs.data.chartSaveFormat = format;
        ClientPrefs.saveSettings( );
        if( PsychUIInputText.focusOn == pathInput )
            PsychUIInputText.focusOn = null;
        var cb = onSave;
        close( );
        if( cb != null )
            cb( p, format );
    }

    function browse( )
    {
        if( busy )
            return;
        var p:String = fixExt( pathInput.text );
        var def:String = null;
        try
        {
            def = p.length > 0 ? FileSystem.absolutePath( p ) : null;
            #if windows if( def != null )
                def = def.replace( '/', '\\' ); #end
        } catch( e:Dynamic ) {}

        busy = true;
        var filter = format == '.thr' ? [new lime.ui.FileDialogFilter( 'Chart (.thr)', 'thr' )] : [new lime.ui.FileDialogFilter( 'Chart (.json)', 'json' )];

        FileDialog.saveFile( lime.app.Application.current.window, function( file:String, _filter:lime.ui.FileDialogFilter )
        {
            busy = false;
            if( file != null && file.length > 0 )
                save( file );
        }, filter, def );
    }

    override function update( elapsed:Float )
    {
        if( busy )
            return; // file explorer is open
        super.update( elapsed );
    }

    override function destroy( )
    {
        if( PsychUIInputText.focusOn == pathInput )
            PsychUIInputText.focusOn = null;
        super.destroy( );
    }
}
