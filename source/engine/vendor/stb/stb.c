// stb.c — the stb libraries the engine uses, their code compiled here once
// (the build compiles every .c in a .internal/vendor/<lib>/ folder):
// stb_image (PNG reading), stb_image_write (PNG writing), stb_truetype (the
// font), stb_vorbis (OGG; src/). stb.odin is how Odin calls them. Files are
// always read and written by the engine (os_native.odin / os_web.odin), so
// they're built without their own stdio code.

#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG // every image (and the atlas) is a PNG
#define STBI_NO_STDIO
#include "stb_image.h"

#define STB_IMAGE_WRITE_IMPLEMENTATION
#define STBI_WRITE_NO_STDIO
#include "stb_image_write.h"

#define STB_TRUETYPE_IMPLEMENTATION
#include "stb_truetype.h"

#define STB_VORBIS_NO_PUSHDATA_API // the whole file is always in memory
#define STB_VORBIS_NO_STDIO
#include "src/stb_vorbis.c"
