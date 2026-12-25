{ MSEgui Copyright (c) 2011 by Martin Schreiber

    See the file COPYING.MSE, included in this distribution,
    for details about the copyright.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
}
//
//under construction
//
unit mseftfontcache;
{$ifdef FPC}{$mode objfpc}{$h+}{$endif}

//todo: limit buffer size

interface
{$ifndef mse_allwarnings}
 {$if fpc_fullversion >= 030100}
  {$warn 5089 off}
  {$warn 5090 off}
  {$warn 5093 off}
  {$warn 6058 off}
 {$endif}
{$endif}

uses
 msefontcache,msegraphics,msestrings,msetypes,mseguiglob,msegraphutils,msehash;

type
 bitmapdataty = record
  width: smallint;
  height: smallint;
  left: smallint;
  top: smallint;
  data: record
  end;
 end;
 pbitmapdataty= ^bitmapdataty;

 tftfontcache = class(tfontcache)
  protected
   procedure internalfreefont(const afont: ptruint); override;
   function internalgetfont(const ainfo: getfontinfoty;
                              out aheight: integer): boolean; override;
   procedure updatefontinfo(const adataoffset: hashoffsetty;
                                var adata: fontcachedataty); override;
   procedure drawglyph(var drawinfo: drawinfoty; const pos: pointty;
                       const bitmap: pbitmapdataty); virtual; abstract;
   function getdataoffsfont(const afont: fontty): hashoffsetty; override;
   function textbackgroundrect(const drawinfo: drawinfoty;
                        const afont: fontty; out arect: rectty): boolean;
   function drawscale(const drawinfo: drawinfoty): integer; virtual;
                    //device pixels per logical unit of the target surface,
                    //default 1. If > 1 the glyphs are rendered with a font
                    //of scale * size, the layout stays the one of the
                    //normal size.
 
   function drawscale120(const drawinfo: drawinfoty): integer; virtual;
                    //device pixels per logical unit in 1/120 (180 = 1.5),
                    //default drawscale * 120
 
  public
   constructor create(var ainstance: tftfontcache);
   destructor destroy; override;
   procedure gettext16width(var drawinfo: drawinfoty); override;
   procedure getchar16widths(var drawinfo: drawinfoty); override;
   procedure getfontmetrics(var drawinfo: drawinfoty); override;
   procedure drawstring16(var drawinfo: drawinfoty;
                                    const afont: fontty); override;
 end;

implementation
uses
 msefreetype,msefontconfig,msefcfontselect,math;
{$ifndef mse_allwarnings}
 {$if fpc_fullversion >= 030100}
  {$warn 5089 off}
  {$warn 5090 off}
  {$warn 5093 off}
  {$warn 6058 off}
 {$endif}
{$endif}

const
 charcount = $10000; //UCS2
 bucketshift = 9;    //charrowlength = 128
 charbucketcount = 1 shl bucketshift;
 charrowlength = charcount div charbucketcount;
 charrowmask = charrowlength - 1;

type
 glyphinfoty = record
  width: smallint;
  leftbearing: smallint;
  rightbearing: smallint;
  bitmap: longword; //buffer offset to bitmapdatatyty 0->not rendered yet
 end;

 pglyphinfoty = ^glyphinfoty;
 charrowty = array[0..charrowlength-1] of longword; //offset in buffer
 pcharrowty = ^charrowty;
 charbucketty = array[0..charbucketcount-1] of longword;
                              //offset to charrowty in buffer
 tftface = class
  private
   fface: pft_face;
   fbuckets: charbucketty;
   fbuffer: pointer;
   fsize: longword;
   fcapacity: longword;
   ffile: string;            //for the scaled face
   findex: integer;
   fheight: integer;         //pixel size of this face / scale
   fscaled: tftface;         //face with scale * fheight pixels, created on demand
   fscaledscale: integer;
  protected
   fdataoffset: hashoffsetty;
   fascent: integer;
   fdescent: integer;
   fglyphheight: integer;
   flinespacing: integer;
   function getbuffer(const asize: integer; const ainit: boolean): longword;
  public
   constructor create(const aface: pft_face);
   destructor destroy; override;
   function getglyph(const achar: msechar; out ainfo: pglyphinfoty;
               const forceload: boolean): boolean;
                            //true if found
   procedure renderglyph(var ainfo: pglyphinfoty);
   function scaledface(const ascale120: integer): tftface;
                            //scale in 1/120, nil if not possible
 end;

{ tftfontcache }

constructor tftfontcache.create(var ainstance: tftfontcache);
begin
 initializefreetype([]);
 {$ifndef mswindows}
 initializefontconfig([]);  //Windows: font files are found by msefcfontselect
 {$endif}
 inherited create(tfontcache(ainstance));
end;

destructor tftfontcache.destroy;
begin
 inherited;
 releasefreetype;
 {$ifndef mswindows}
 releasefontconfig;
 {$endif}
end;

procedure tftfontcache.internalfreefont(const afont: ptruint);
begin
 tftface(pointer(afont)).free;
end;

function tftfontcache.internalgetfont(const ainfo: getfontinfoty;
                                            out aheight: integer): boolean;
var
 ftface: pft_face;
 str1: string;
 int1: integer;
begin
 result:= false;
 with ainfo do begin
  if getfcfontfile(ainfo,str1,int1,aheight) then begin
   if ft_new_face(ftlib,pchar(str1),int1,ftface) = 0 then begin
    if ft_set_pixel_sizes(ftface,0,aheight) = 0 then begin
     pointer(fontdata^.font):= tftface.create(ftface);
     with tftface(pointer(fontdata^.font)) do begin
      ffile:= str1;
      findex:= int1;
      fheight:= aheight;
     end;
     result:= true;
    end;
   end;
  end;
 end;
end;

procedure tftfontcache.updatefontinfo(const adataoffset: hashoffsetty;
                                              var adata: fontcachedataty);
var
 scale: real;
begin
 with tftface(pointer(adata.font)),fface^ do begin
  fdataoffset:= adataoffset;
  scale:= adata.height/units_per_em;
  fascent:= round(ascender*scale);
  fdescent:= -round(descender*scale);
  fglyphheight:= fascent+fdescent;
  flinespacing:= ceil(height*scale);
  adata.ascent:= fascent;
  adata.descent:= fdescent;
  adata.height:= fglyphheight;
  adata.linespacing:= flinespacing;
  adata.caretshift:= 0;
 end;
end;

procedure tftfontcache.gettext16width(var drawinfo: drawinfoty);
var
 po1: pmsecharaty;
 po3: pglyphinfoty;
 face1: tftface;
 int1,int2: integer;
begin
 with drawinfo.gettext16width do begin
  face1:= tftface(pointer(fontdata^.font));
  po1:= pointer(text);
  face1:= tftface(pointer(fontdata^.font));
  int2:= 0;
  for int1:= count-1 downto 0 do begin
   if face1.getglyph(po1^[int1],po3,false) then begin
    int2:= int2 + po3^.width;
   end
  end;
  result:= int2;
 end;
end;

procedure tftfontcache.getchar16widths(var drawinfo: drawinfoty);
var
 int1: integer;
 po1: pmsecharaty;
 po2: pintegeraty;
 po3: pglyphinfoty;
 face1: tftface;
begin
 with drawinfo.getchar16widths do begin
  face1:= tftface(pointer(fontdata^.font));
  po1:= pointer(text);
  po2:= pointer(resultpo);
  for int1:= count-1 downto 0 do begin
   if face1.getglyph(po1^[int1],po3,false) then begin
    po2^[int1]:= po3^.width;
   end
   else begin
    po2^[int1]:= 0;
   end;
  end;
 end;
end;

procedure tftfontcache.getfontmetrics(var drawinfo: drawinfoty);
var
 face: tftface;
 po1: pglyphinfoty;
begin
 with drawinfo.getfontmetrics do begin
  face:= tftface(pointer(fontdata^.font));
  if face.getglyph(msechar(char),po1,false) then begin //todo: 32bit
   with resultpo^ do begin
    width:= po1^.width;
    leftbearing:= po1^.leftbearing;
    rightbearing:= po1^.rightbearing; //correct???
   end;
  end
  else begin
   with resultpo^ do begin
    width:= 0;
    leftbearing:= 0;
    rightbearing:= 0;
   end;
  end;
 end;
end;

function tftfontcache.textbackgroundrect(const drawinfo: drawinfoty;
                               const afont: fontty; out arect: rectty): boolean;

var
 face: tftface;
 po1: pglyphinfoty;
 po2: pmsecharaty;
 int1,int2: integer;
begin
 result:= false;
 with drawinfo,text16pos do begin
  if count = 0 then begin
   arect:= nullrect;
   exit;
  end;
  face:= tftface(pointer(afont));
  po2:= pointer(text);
  if face.getglyph(po2^[0],po1,false) then begin
   with arect do begin
    x:= text16pos.pos^.x {+ po1^.leftbearing};
    int2:= po1^.width {- po1^.leftbearing};
    for int1:= 1 to count - 1 do begin
     if face.getglyph(po2^[int1],po1,false) then begin
      int2:= int2+po1^.width;
     end;
    end;
    cx:= int2 {+ po1^.rightbearing};
    y:= text16pos.pos^.y - face.fascent;
    cy:= face.fglyphheight;
   end;
   result:= true;
  end;
 end;
end;

function tftfontcache.drawscale(const drawinfo: drawinfoty): integer;
begin
 result:= 1;
end;

function tftfontcache.drawscale120(const drawinfo: drawinfoty): integer;
begin
 result:= drawscale(drawinfo) * 120;
end;

function scalemul(const v,s120: integer): integer;
                              //round(v * s120 / 120), halves round up
var
 i64: int64;
begin
 i64:= int64(v) * s120 + 60;
 if i64 >= 0 then begin
  result:= i64 div 120;
 end
 else begin
  result:= -((-i64 + 119) div 120);
 end;
end;

procedure tftfontcache.drawstring16(var drawinfo: drawinfoty;
                                                     const afont: fontty);
var
 face,sface: tftface;
 po1,po4: pglyphinfoty;
 po2: pmsecharaty;
 po3: pbitmapdataty;
 int1,sc: integer;
 pt1: pointty;
 y1,xl: integer;
begin
 with drawinfo,text16pos do begin
  if count = 0 then begin
   exit;
  end;
  sc:= drawscale120(drawinfo);
  face:= tftface(pointer(afont));
  po2:= pointer(text);
  sface:= nil;
  if sc > 120 then begin
   sface:= face.scaledface(sc);
  end;
  if sface = nil then begin               //normal size
   pt1.x:= pos^.x + origin.x;
   y1:= pos^.y + origin.y - 1;
   for int1:= 0 to count-1 do begin
    if face.getglyph(po2^[int1],po1,true) then begin
     if po1^.bitmap = 0 then begin
      face.renderglyph(po1);
     end;
     if po1^.bitmap <> 0 then begin //render error otherwise
      po3:= pointer(pchar(face.fbuffer)+po1^.bitmap);
      pt1.x:= pt1.x + po3^.left;
      pt1.y:= y1 - po3^.top;
      drawglyph(drawinfo,pt1,po3);
      pt1.x:= pt1.x - po3^.left;
     end;
     pt1.x:= pt1.x + po1^.width;
    end;
   end;
  end
  else begin                              //scaled: layout of the normal size,
   xl:= pos^.x + origin.x;                //glyphs of the large face
   y1:= scalemul(pos^.y + origin.y,sc) - 1;
   for int1:= 0 to count-1 do begin
    if face.getglyph(po2^[int1],po1,false) then begin  //advance, normal size
     if sface.getglyph(po2^[int1],po4,true) then begin
      if po4^.bitmap = 0 then begin
       sface.renderglyph(po4);
      end;
      if po4^.bitmap <> 0 then begin
       po3:= pointer(pchar(sface.fbuffer)+po4^.bitmap);
       pt1.x:= scalemul(xl,sc) + po3^.left;
       pt1.y:= y1 - po3^.top;
       drawglyph(drawinfo,pt1,po3);
      end;
     end;
     xl:= xl + po1^.width;
    end;
   end;
  end;
 end;
end;

function tftfontcache.getdataoffsfont(const afont: fontty): hashoffsetty;
begin
 result:= tftface(pointer(afont)).fdataoffset;
end;

{ tftface }

constructor tftface.create(const aface: pft_face);
begin
 fface:= aface;
 fsize:= sizeof(longword); //dummy
 fcapacity:= 1024;
 getmem(fbuffer,fcapacity);
end;

destructor tftface.destroy;
begin
 fscaled.free;
 inherited;
 freemem(fbuffer);
 ft_done_face(fface);
end;

function tftface.scaledface(const ascale120: integer): tftface;
var
 ftface: pft_face;
begin
 result:= nil;
 if (ascale120 < 120) or (ffile = '') then begin
  exit;
 end;
 if (fscaled <> nil) and (fscaledscale = ascale120) then begin
  result:= fscaled;
  exit;
 end;
 if ft_new_face(ftlib,pchar(ffile),findex,ftface) = 0 then begin
  if ft_set_pixel_sizes(ftface,0,(fheight * ascale120 + 60) div 120) = 0 then begin
   fscaled.free;                      //other scale, the old glyphs are useless
   fscaled:= tftface.create(ftface);
   fscaledscale:= ascale120;
   result:= fscaled;
  end
  else begin
   ft_done_face(ftface);
  end;
 end;
end;

function tftface.getbuffer(const asize: integer;
               const ainit: boolean): longword;
begin
 result:= fsize;
 fsize:= (fsize + asize + 3) and not 3; //4 byte align
 if fsize > fcapacity then begin
  while fcapacity < fsize do begin       //a big glyph may need more than
   fcapacity:= fcapacity * 2 - fcapacity div 2;  //one step of * 1.5
  end;
  reallocmem(fbuffer,fcapacity);
 end;
 if ainit then begin
  fillchar((pchar(fbuffer)+result)^,asize,0);
 end;
end;

procedure tftface.renderglyph(var ainfo: pglyphinfoty);
           //must be called after getglyph
var
 po1: pchar;
 so,de: pbyteaty;
 int1,int2,int3,mode: integer;
 bm1: pbitmapdataty;
begin
 if ft_render_glyph(fface^.glyph,ft_render_mode_normal) = 0 then begin
  with fface^.glyph^,bitmap do begin
   mode:= ord(pixel_mode);       //1 = mono, 2 = gray, 7 = BGRA color
   po1:= fbuffer;
   int3:= getbuffer(sizeof(bitmapdataty) + width * rows,false);
   ainfo:= pointer(pchar(ainfo) +
                     (pchar(fbuffer) - pchar(po1)));
   ainfo^.bitmap:= int3;
   bm1:= pointer(pchar(fbuffer)+int3);
   bm1^.width:= width;
   bm1^.height:= rows;
   bm1^.left:= bitmap_left;
   bm1^.top:= bitmap_top-rows;
   de:= @bm1^.data;
   if pitch < 0 then begin
    so:= buffer;
   end
   else begin
    so:= pointer(pchar(buffer)+(rows-1)*pitch);
   end;
   for int1:= rows - 1 downto 0 do begin
    case mode of
     1: begin                    //1 bit per pixel, most significant bit first
      for int2:= 0 to width-1 do begin
       if ((so^[int2 shr 3] shr (7 - (int2 and 7))) and 1) <> 0 then begin
        de^[int2]:= 255;
       end
       else begin
        de^[int2]:= 0;
       end;
      end;
     end;
     7: begin                    //32 bit BGRA (color fonts), use the alpha
      for int2:= 0 to width-1 do begin
       de^[int2]:= so^[int2*4+3];
      end;
     end;
     else begin                  //8 bit gray
      for int2:= width-1 downto 0 do begin
       de^[int2]:= so^[int2];
      end;
     end;
    end;
    de:= pointer(pchar(de)+width);
    so:= pointer(pchar(so)-pitch);
   end;
  end;
 end
end;
                         //todo: 32bit
function tftface.getglyph(const achar: msechar; out ainfo: pglyphinfoty;
                        const forceload: boolean): boolean;
var
 int1,int2,int3: integer;
 po1: pcharrowty;
begin
 result:= true;
 int1:= word(achar) shr bucketshift;
 int2:= word(achar) and charrowmask;
 if fbuckets[int1] = 0 then begin
  fbuckets[int1]:= getbuffer(sizeof(charrowty),true);
 end;
 po1:= pcharrowty(pchar(fbuffer)+fbuckets[int1]);
 int3:= po1^[int2];
 if int3 = 0 then begin
  if ft_load_glyph(fface,ft_get_char_index(fface,ord(achar)),
                                          ft_load_default) = 0 then begin
   int3:= getbuffer(sizeof(glyphinfoty),false);
   po1:= pcharrowty(pchar(fbuffer)+fbuckets[int1]); //fbuffer may have moved
   po1^[int2]:= int3;
   ainfo:= pglyphinfoty(pchar(fbuffer)+int3);
   with fface^.glyph^ do begin
    ainfo^.width:= ftpostopixel(advance.x);
    ainfo^.leftbearing:= ftpostopixel(metrics.horibearingx);
    ainfo^.rightbearing:= ftpostopixel(metrics.horiadvance-metrics.width);
   end;
   ainfo^.bitmap:= 0; //not rendered yet
  end
  else begin
   ainfo:= nil;
   result:= false;
  end;
 end
 else begin
  if forceload then begin
   if ft_load_glyph(fface,ft_get_char_index(fface,ord(achar)),
                                              ft_load_default) <> 0 then begin
    result:= false;
   end;
  end;
  ainfo:= pglyphinfoty(pchar(fbuffer)+int3);
 end;
end;

end.
