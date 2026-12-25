const
 {$ifdef windows}
 SDLLibName = 'SDL2.dll';
 {$else}
  {$ifdef darwin}
 SDLLibName = 'libSDL2.dylib';
  {$else}
 SDLLibName = 'libSDL2.so';
  {$endif}
 {$endif}

type
 UInt32 = Cardinal;  
 PUInt8 = pbyte;
 UInt8 = byte;
 UInt16 = word;
