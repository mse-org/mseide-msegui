{ AT-SPI step 2: test program for mseatspi.pas.
  Shows a window with a label, a button and an edit field and publishes
  them on the accessibility bus. Start Orca (orca &) and then ./atspitest }
program atspitest;
{$ifdef FPC}{$mode objfpc}{$h+}{$endif}
uses
 {$ifdef FPC}{$ifdef unix}cthreads,{$endif}{$endif}
 classes,msegui,mseforms,msetypes,msestrings,msetimer,msesimplewidgets,
 msedataedits,mseatspi,sysutils;

var
 sdldebug: boolean = true;

procedure say(const atext: string);
begin
 if sdldebug then begin
  writeln(atext);
  flush(output);
 end;
end;

type
 ttester = class
  private
   ftimer: tsimpletimer;
   procedure dotimer(const sender: tobject);
  public
   constructor create();
 end;

constructor ttester.create();
begin
 ftimer:= tsimpletimer.create(300000,@dotimer,true,[to_single]);
end;

procedure ttester.dotimer(const sender: tobject);
begin
 if atspienable() then begin
  say('AT-SPI enabled');
 end
 else begin
  say('AT-SPI failed: '+atspilasterror());
 end;
end;

var
 fo: tmainform;
 lab: tlabel;
 but: tbutton;
 ed: tstringedit;
 tester: ttester;
begin
 atspidebug:= sdldebug;
 say('1 start');
 application.createform(tmainform,fo);
 fo.caption:= 'atspitest';
 fo.bounds_cx:= 400;
 fo.bounds_cy:= 200;
 lab:= tlabel.create(fo);
 lab.parentwidget:= fo;
 lab.caption:= 'Hello from MSEgui';
 lab.bounds_x:= 10;
 lab.bounds_y:= 10;
 lab.bounds_cx:= 200;
 lab.bounds_cy:= 24;
 but:= tbutton.create(fo);
 but.parentwidget:= fo;
 but.caption:= 'Press me';
 but.bounds_x:= 10;
 but.bounds_y:= 50;
 but.bounds_cx:= 120;
 but.bounds_cy:= 28;
 ed:= tstringedit.create(fo);
 ed.parentwidget:= fo;
 ed.value:= 'Some text';
 ed.bounds_x:= 10;
 ed.bounds_y:= 100;
 ed.bounds_cx:= 250;
 ed.bounds_cy:= 24;
 fo.show();
 tester:= ttester.create();
 say('2 running');
 application.run();
 say('3 finished');
end.
