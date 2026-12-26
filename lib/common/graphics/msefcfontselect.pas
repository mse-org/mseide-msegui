{ MSEgui Copyright (c) 1999-2011 by Martin Schreiber

    See the file COPYING.MSE, included in this distribution,
    for details about the copyright.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
}
unit msefcfontselect;
{$ifdef FPC}{$mode objfpc}{$h+}{$endif}
interface
uses
 msegraphics,msetypes,msefontconfig;

const
 highresfontshift = 6;  //64
 highresfontfakt = 1 shl highresfontshift;
 highresfontmask = highresfontfakt - 1;

type
 fontnamety = (
      fn_foundry,fn_family_name,fn_weight_name,fn_slant,fn_setwidth_name,
      fn_addstyle_name,fn_pixel_size,fn_point_size,fn_resolution_x,
      fn_resolution_y,fn_spacing,fn_average_width,fn_charset_registry,
      fn_encoding);
 fontinfoty = array[fontnamety] of string;

procedure setupfontinfo(const fontdata: fontdataty; var fontinfo: fontinfoty);
procedure setfontinfoname(const aname: string; var ainfo: fontinfoty);
function buildxftpat(const fontdata: fontdataty;
               const fontinfo: fontinfoty; const highres: boolean): pfcpattern;
function getfcfontfile(const ainfo: getfontinfoty; out filename: string;
                          out index: integer; out height: integer): boolean;

var
 defaultfontinfo: fontinfoty;
 simpledefaultfont: boolean;
 hasdefaultfontarg: boolean;//true if -fn
 noxft: boolean;

implementation
uses
 sysutils,msestrings,msegraphutils,msectypes;

procedure setfontinfoname(const aname: string; var ainfo: fontinfoty);
var
 ar1: stringarty;
begin
 ar1:= splitstring(aname,':');
 if (high(ar1) = 1) and (ar1[0] <> '') and (ar1[1] <> '') then begin
  ainfo[fn_foundry]:= ar1[0];
  ainfo[fn_family_name]:= ar1[1];
 end
 else begin
  ainfo[fn_family_name]:= aname;
 end;
end;

procedure setupfontinfo(const fontdata: fontdataty; var fontinfo: fontinfoty);
var
 ar1: stringarty;
 height1,width1: integer;
begin
{$ifdef mse_debuggdisync}
 checkgdilock;
{$endif}
 ar1:= nil; //compiler warning;
 fontinfo:= defaultfontinfo;
 with pfontdataty(@fontdata)^ do begin
  height1:= (h.d.height + fontsizeroundvalue) shr fontsizeshift;
  width1:= (h.d.width + fontsizeroundvalue) shr fontsizeshift;
  if height1 <> 0 then begin
   fontinfo[fn_pixel_size]:= inttostr(height1);
  end;
  if width1 <> 0 then begin
   fontinfo[fn_average_width]:= inttostr(width1);
  end;
  if h.charset <> '' then begin
   ar1:= splitstring(h.charset,'-');
   fontinfo[fn_charset_registry]:= ar1[0];
   if high(ar1) > 0 then begin
    fontinfo[fn_encoding]:= ar1[1];
   end;
  end;
  if h.name <> '' then begin
   setfontinfoname(h.name,fontinfo);
  end
  else begin
  end;
  if fs_bold in h.d.style then begin
   fontinfo[fn_weight_name]:= 'bold';
  end;
  if fs_italic in h.d.style then begin
   fontinfo[fn_slant]:= 'i';
  end;
 end;
end;

function buildxftpat(const fontdata: fontdataty;
                  const fontinfo: fontinfoty; const highres: boolean): pfcpattern;
var
 int1: integer;
// str1: ansistring;
 mat1: tfcmatrix;
 rea1: real;
begin
{$ifdef mse_debuggdisync}
 checkgdilock;
{$endif}
 with fontdata do begin
//  if fontinfo[fn_charset_registry] <> '*' then begin
//   str1:= fontinfo[fn_charset_registry];
//   if fontinfo[fn_encoding] <> '*' then begin
//    str1:= str1 +'-'+fontinfo[fn_encoding];
//   end;
//   result:= fcnameparse(pansichar(str1));
//  end
//  else begin
   result:= fcpatterncreate();
//  end;
  if fontinfo[fn_foundry] <> '*' then begin
   fcpatternaddstring(result,fc_foundry,pansichar(fontinfo[fn_foundry]));
  end;
  if (h.d.familyoptions = []) then begin
   if (h.d.pitchoptions = []) and (fontinfo[fn_family_name] <> '*') then begin
    fcpatternaddstring(result,fc_family,pansichar(fontinfo[fn_family_name]));
   end;
  end
  else begin
   if foo_helvetica in h.d.familyoptions then begin
    fcpatternaddstring(result,fc_family,'sans');
   end
   else begin
    if foo_roman in h.d.familyoptions then begin
     fcpatternaddstring(result,fc_family,'serif');
    end
    else begin
     if foo_decorative in h.d.familyoptions then begin
     end
     else begin
      if foo_script in h.d.familyoptions then begin
      end;
     end;
    end;
   end;
  end;
  if fs_bold in h.d.style then begin
   fcpatternaddinteger(result,fc_weight,fc_weight_bold);
  end;
  if fs_italic in h.d.style then begin
   fcpatternaddinteger(result,fc_slant,fc_slant_italic);
  end;
  if fontinfo[fn_pixel_size] <> '*' then begin
   if trystrtofloat(fontinfo[fn_pixel_size],rea1) then begin
    if highres then begin
     rea1:= rea1 * highresfontfakt;
    end;
//    fcpatternadddouble(result,fc_pixel_size,rea1);
                              //double does not work on raspberry pi
    fcpatternaddinteger(result,fc_pixel_size,round(rea1));
   end;
  end;
  if fontinfo[fn_average_width] <> '*' then begin
   if trystrtoint(fontinfo[fn_average_width],int1) then begin
    int1:= (int1 + 5) div 10;
    fcpatternaddinteger(result,fc_char_width,int1);
   end;
  end;
  if foo_fixed in h.d.pitchoptions then begin
   fcpatternaddinteger(result,fc_spacing,fc_mono);
  end;
  if foo_proportional in h.d.pitchoptions then begin
   fcpatternaddinteger(result,fc_spacing,fc_proportional);
  end;
  if [foo_antialiased,foo_antialiased2]*h.d.antialiasedoptions <> [] then begin
   fcpatternaddbool(result,fc_antialias,true);
  end;
  if foo_nonantialiased in h.d.antialiasedoptions then begin
   fcpatternaddbool(result,fc_antialias,false);
  end;
  if (h.d.xscale <> 1.0) or (h.d.rotation <> 0) then begin
   fcmatrixinit(mat1);
   mat1.xx:= h.d.xscale;
   if h.d.rotation <> 0 then begin
    fcmatrixrotate(@mat1,cos(h.d.rotation),sin(h.d.rotation));
   end;
   fcpatternaddmatrix(result,fc_matrix,@mat1);
  end;
  {
  if foo_xcore in xcoreoptions then begin
   str1:= str1 + ':core=1';
  end;
  if foo_noxcore in xcoreoptions then begin
   str1:= str1 + ':core=0';
  end;
  }
 end;
end;

{$ifdef mswindows}
//Windows: no FontConfig needed, the font files are searched in the
//Windows font directories by a table of well known font families.

type
 winfontfamilyty = record
  names: string;                    //lowercase names separated by '|'
  fontfiles: array[0..3] of string; //regular,bold,italic,bold italic
 end;

const
 winfontfamilycount = 13;
 winfontfamilies: array[0..winfontfamilycount-1] of winfontfamilyty = (
  (names: '|arial|helvetica|sans|sans-serif|';
   fontfiles: ('arial.ttf','arialbd.ttf','ariali.ttf','arialbi.ttf')),
  (names: '|segoe ui|';
   fontfiles: ('segoeui.ttf','segoeuib.ttf','segoeuii.ttf','segoeuiz.ttf')),
  (names: '|tahoma|';
   fontfiles: ('tahoma.ttf','tahomabd.ttf','tahoma.ttf','tahomabd.ttf')),
  (names: '|verdana|';
   fontfiles: ('verdana.ttf','verdanab.ttf','verdanai.ttf','verdanaz.ttf')),
  (names: '|calibri|';
   fontfiles: ('calibri.ttf','calibrib.ttf','calibrii.ttf','calibriz.ttf')),
  (names: '|times new roman|times|serif|';
   fontfiles: ('times.ttf','timesbd.ttf','timesi.ttf','timesbi.ttf')),
  (names: '|georgia|';
   fontfiles: ('georgia.ttf','georgiab.ttf','georgiai.ttf','georgiaz.ttf')),
  (names: '|courier new|courier|';
   fontfiles: ('cour.ttf','courbd.ttf','couri.ttf','courbi.ttf')),
  (names: '|consolas|monospace|mono|';
   fontfiles: ('consola.ttf','consolab.ttf','consolai.ttf','consolaz.ttf')),
  (names: '|lucida console|';
   fontfiles: ('lucon.ttf','lucon.ttf','lucon.ttf','lucon.ttf')),
  (names: '|dejavu sans|';
   fontfiles: ('dejavusans.ttf','dejavusans-bold.ttf',
               'dejavusans-oblique.ttf','dejavusans-boldoblique.ttf')),
  (names: '|dejavu sans mono|';
   fontfiles: ('dejavusansmono.ttf','dejavusansmono-bold.ttf',
               'dejavusansmono-oblique.ttf','dejavusansmono-boldoblique.ttf')),
  (names: '|dejavu serif|';
   fontfiles: ('dejavuserif.ttf','dejavuserif-bold.ttf',
               'dejavuserif-italic.ttf','dejavuserif-bolditalic.ttf'))
 );
 //fallback order of the families, -1 = end, kind: 0 = sans, 1 = serif, 2 = mono
 winfontchains: array[0..2] of array[0..5] of integer =
   ((0,1,2,3,4,10),(5,6,12,0,-1,-1),(7,8,9,11,0,-1));

function winfontkind(const afamily: integer): integer;
                 //fallback chain of a family: 0 = sans, 1 = serif, 2 = mono
begin
 case afamily of
  5,6,12: begin
   result:= 1;
  end;
  7,8,9,11: begin
   result:= 2;
  end;
  else begin
   result:= 0;
  end;
 end;
end;

var
 winfontdirs: array[0..1] of string;
 winfontdirsok: boolean;

procedure initwinfontdirs;
var
 str1: string;
begin
 if not winfontdirsok then begin
  winfontdirsok:= true;
  str1:= getenvironmentvariable('SystemRoot');
  if str1 = '' then begin
   str1:= getenvironmentvariable('WINDIR');
  end;
  if str1 = '' then begin
   str1:= 'C:\Windows';
  end;
  winfontdirs[0]:= includetrailingpathdelimiter(str1)+'Fonts\';
  str1:= getenvironmentvariable('LOCALAPPDATA');
  if str1 <> '' then begin
   winfontdirs[1]:= includetrailingpathdelimiter(str1)+
                                                  'Microsoft\Windows\Fonts\';
  end
  else begin
   winfontdirs[1]:= '';
  end;
 end;
end;

function findwinfontfile(const afile: string): string;
var
 int1: integer;
begin
 result:= '';
 initwinfontdirs;
 for int1:= 0 to high(winfontdirs) do begin
  if (winfontdirs[int1] <> '') and fileexists(winfontdirs[int1]+afile) then begin
   result:= winfontdirs[int1]+afile;
   break;
  end;
 end;
end;

function findanywinfontfile: string;
var
 int1: integer;
 info1: tsearchrec;
begin
 result:= '';
 initwinfontdirs;
 for int1:= 0 to high(winfontdirs) do begin
  if winfontdirs[int1] <> '' then begin
   if findfirst(winfontdirs[int1]+'*.ttf',faanyfile,info1) = 0 then begin
    result:= winfontdirs[int1]+info1.name;
    findclose(info1);
    break;
   end;
   findclose(info1);
  end;
 end;
end;

function matchwinfontfamily(const aname: string): integer;
var
 int1: integer;
 str1: string;
begin
 result:= -1;
 if aname <> '' then begin
  str1:= '|'+aname+'|';
  for int1:= 0 to winfontfamilycount-1 do begin
   if pos(str1,winfontfamilies[int1].names) > 0 then begin
    result:= int1;
    break;
   end;
  end;
 end;
end;

function pickwinfontfile(const afamily: integer;
                          const abold,aitalic: boolean): string;
var
 int1: integer;
begin
 int1:= 0;
 if abold then begin
  int1:= 1;
 end;
 if aitalic then begin
  inc(int1,2);
 end;
 with winfontfamilies[afamily] do begin
  result:= findwinfontfile(fontfiles[int1]);
  if (result = '') and (int1 = 3) then begin
   result:= findwinfontfile(fontfiles[1]);   //bold only
  end;
  if (result = '') and (int1 <> 0) then begin
   result:= findwinfontfile(fontfiles[0]);   //regular
  end;
 end;
end;

function getfcfontfile(const ainfo: getfontinfoty; out filename: string;
                            out index: integer; out height: integer): boolean;
var
 fontinfo: fontinfoty;
 name1,str1: string;
 kind,fam1,int1: integer;
 bold1,italic1: boolean;
begin
 result:= false;
 filename:= '';
 index:= 0;
 height:= 14;
 setupfontinfo(ainfo.fontdata^,fontinfo);
 if (fontinfo[fn_pixel_size] <> '') and
          (not trystrtoint(fontinfo[fn_pixel_size],height) or (height <= 0)) then begin
  height:= 14;
 end;
 name1:= '';
 kind:= 0;
 with ainfo.fontdata^ do begin
  bold1:= fs_bold in h.d.style;
  italic1:= fs_italic in h.d.style;
  if h.d.familyoptions = [] then begin
   if h.d.pitchoptions = [] then begin
    name1:= lowercase(trim(fontinfo[fn_family_name]));
    if name1 = '*' then begin
     name1:= '';
    end;
   end
   else begin
    if foo_fixed in h.d.pitchoptions then begin
     kind:= 2;
    end;
   end;
  end
  else begin
   if foo_roman in h.d.familyoptions then begin
    kind:= 1;
   end;
  end;
 end;
 fam1:= matchwinfontfamily(name1);
 if fam1 >= 0 then begin
  filename:= pickwinfontfile(fam1,bold1,italic1);
  if filename = '' then begin
   kind:= winfontkind(fam1);   //file not installed: stay in the same kind,
  end;                         //a missing mono font must not become sans
 end
 else begin
  if name1 <> '' then begin
   if (pos('mono',name1) > 0) or (pos('courier',name1) > 0) or
      (pos('consol',name1) > 0) or (pos('fixed',name1) > 0) then begin
    kind:= 2;
   end
   else begin
    if ((pos('serif',name1) > 0) and (pos('sans',name1) = 0)) or
                                           (pos('times',name1) > 0) then begin
     kind:= 1;
    end;
   end;
   str1:= stringreplace(name1,' ','',[rfreplaceall]);
   filename:= findwinfontfile(str1+'.ttf');  //font file name
  end;
 end;
 if filename = '' then begin
  for int1:= 0 to high(winfontchains[kind]) do begin
   fam1:= winfontchains[kind][int1];
   if fam1 < 0 then begin
    break;
   end;
   filename:= pickwinfontfile(fam1,bold1,italic1);
   if filename <> '' then begin
    break;
   end;
  end;
 end;
 if filename = '' then begin
  filename:= findanywinfontfile;
 end;
 result:= filename <> '';
end;
{$else}
function getfcfontfile(const ainfo: getfontinfoty; out filename: string;
                            out index: integer; out height: integer): boolean;
var
 fontinfo: fontinfoty;
 po1,po2: pfcpattern;
 res1: tfcresult;
 po3: pchar;
 int1: integer;
 do1: cdouble;
begin
 result:= false;
 filename:= '';
 index:= 0;
 setupfontinfo(ainfo.fontdata^,fontinfo);
 po1:= buildxftpat(ainfo.fontdata^,fontinfo,false);
 fcconfigsubstitute(nil,po1,fcmatchpattern);
 fcdefaultsubstitute(po1);
 po2:= fcfontmatch(nil,po1,@res1);
 if po2 <> nil then begin
  if fcpatterngetstring(po2,'file',0,@po3) = fcresultmatch then begin
   filename:= po3;
  end;
  if fcpatterngetinteger(po2,'index',0,@int1) = fcresultmatch then begin
   index:= int1;
  end;
  if fcpatterngetdouble(po2,'pixelsize',0,@do1) = fcresultmatch then begin
   height:= round(do1);
  end
  else begin
   if fontinfo[fn_pixel_size] <> '' then begin
    height:= strtoint(fontinfo[fn_pixel_size]);
   end
   else begin
    height:= 14;
   end;
  end;
  result:= true;
  fcpatterndestroy(po2);
 end;
 fcpatterndestroy(po1);
end;
{$endif}

procedure x11initdefaultfont;
var
 int1,int2: integer;
 str1: string;
 av: pcharpoaty;
 ac: pinteger;
 ar1: stringarty;
 en1: fontnamety;
begin
 ar1:= nil; //compiler warning
 simpledefaultfont:= false;
 for en1:= low(fontnamety) to high(fontnamety) do begin
  defaultfontinfo[en1]:= '*';
 end;
 defaultfontinfo[fn_family_name]:= 'helvetica';
 defaultfontinfo[fn_weight_name]:= 'medium';
 defaultfontinfo[fn_slant]:= 'r';
 defaultfontinfo[fn_pixel_size]:= '12';
 defaultfontinfo[fn_charset_registry]:= 'iso10646';
 defaultfontinfo[fn_encoding]:= '1';
 ac:= {$ifdef FPC}@argc{$else}@argcount{$endif};
 av:= pcharpoaty({$ifdef FPC}argv{$else}argvalues{$endif});
 for int1:= ac^ - 1 downto 1 do begin
  if (av^[int1] = '-fn') or (av^[int1] = '-font') then begin
   hasdefaultfontarg:= true;
   if int1 < ac^ - 1 then begin
    str1:= av^[int1+1];
    if (length(str1) > 0) then begin
     if str1[1] = '-' then begin
      ar1:= splitstring(str1,'-');
      for int2:= 1 to high(ar1) do begin
       str1:= trim(ar1[int2]);
       if str1 <> '*' then begin
        defaultfontinfo[fontnamety(int2-1)]:= str1;
       end;
       if int2 = ord(high(fontnamety)) then begin
        break;
       end;
      end;
      noxft:=
       (high(ar1) > ord(high(fontnamety))+1) and
             (ar1[ord(high(fontnamety))+2] ='noxft');
     end
     else begin
      setfontinfoname(str1,defaultfontinfo);
//      defaultfontinfo[fn_family_name]:= str1;
      simpledefaultfont:= true;
     end;
     dec(ac^,2); //remove font arguments
     if int1 < ac^ then begin
      move(av^[int1+2],av^[int1],(ac^-int1)*sizeof(av^[0]));
     end;
     av^[ac^]:= nil;
    end;
   end;
   break;
  end;
 end;
end;

initialization
 x11initdefaultfont;
{$ifdef mswindows}
// defaultfontinfo[fn_family_name]:= 'Tahoma';
 defaultfontinfo[fn_family_name]:= 'Arial';
{$endif}
end.
