// window_linux.c — the window on Linux: X11 (XInput2 for the mouse locked),
// the clipboard, fullscreen. Included by window.c. Began as sokol_app's
// (LICENSE). bgfx draws into the window (OpenGL through EGL, or Vulkan).

/* see GLFW's xkb_unicode.c */
static const struct _wnd_x11_codepair {
    uint16_t keysym;
    uint16_t ucs;
} _wnd_x11_keysymtab[] = {
    {0x01a1, 0x0104},
    {0x01a2, 0x02d8},
    {0x01a3, 0x0141},
    {0x01a5, 0x013d},
    {0x01a6, 0x015a},
    {0x01a9, 0x0160},
    {0x01aa, 0x015e},
    {0x01ab, 0x0164},
    {0x01ac, 0x0179},
    {0x01ae, 0x017d},
    {0x01af, 0x017b},
    {0x01b1, 0x0105},
    {0x01b2, 0x02db},
    {0x01b3, 0x0142},
    {0x01b5, 0x013e},
    {0x01b6, 0x015b},
    {0x01b7, 0x02c7},
    {0x01b9, 0x0161},
    {0x01ba, 0x015f},
    {0x01bb, 0x0165},
    {0x01bc, 0x017a},
    {0x01bd, 0x02dd},
    {0x01be, 0x017e},
    {0x01bf, 0x017c},
    {0x01c0, 0x0154},
    {0x01c3, 0x0102},
    {0x01c5, 0x0139},
    {0x01c6, 0x0106},
    {0x01c8, 0x010c},
    {0x01ca, 0x0118},
    {0x01cc, 0x011a},
    {0x01cf, 0x010e},
    {0x01d0, 0x0110},
    {0x01d1, 0x0143},
    {0x01d2, 0x0147},
    {0x01d5, 0x0150},
    {0x01d8, 0x0158},
    {0x01d9, 0x016e},
    {0x01db, 0x0170},
    {0x01de, 0x0162},
    {0x01e0, 0x0155},
    {0x01e3, 0x0103},
    {0x01e5, 0x013a},
    {0x01e6, 0x0107},
    {0x01e8, 0x010d},
    {0x01ea, 0x0119},
    {0x01ec, 0x011b},
    {0x01ef, 0x010f},
    {0x01f0, 0x0111},
    {0x01f1, 0x0144},
    {0x01f2, 0x0148},
    {0x01f5, 0x0151},
    {0x01f8, 0x0159},
    {0x01f9, 0x016f},
    {0x01fb, 0x0171},
    {0x01fe, 0x0163},
    {0x01ff, 0x02d9},
    {0x02a1, 0x0126},
    {0x02a6, 0x0124},
    {0x02a9, 0x0130},
    {0x02ab, 0x011e},
    {0x02ac, 0x0134},
    {0x02b1, 0x0127},
    {0x02b6, 0x0125},
    {0x02b9, 0x0131},
    {0x02bb, 0x011f},
    {0x02bc, 0x0135},
    {0x02c5, 0x010a},
    {0x02c6, 0x0108},
    {0x02d5, 0x0120},
    {0x02d8, 0x011c},
    {0x02dd, 0x016c},
    {0x02de, 0x015c},
    {0x02e5, 0x010b},
    {0x02e6, 0x0109},
    {0x02f5, 0x0121},
    {0x02f8, 0x011d},
    {0x02fd, 0x016d},
    {0x02fe, 0x015d},
    {0x03a2, 0x0138},
    {0x03a3, 0x0156},
    {0x03a5, 0x0128},
    {0x03a6, 0x013b},
    {0x03aa, 0x0112},
    {0x03ab, 0x0122},
    {0x03ac, 0x0166},
    {0x03b3, 0x0157},
    {0x03b5, 0x0129},
    {0x03b6, 0x013c},
    {0x03ba, 0x0113},
    {0x03bb, 0x0123},
    {0x03bc, 0x0167},
    {0x03bd, 0x014a},
    {0x03bf, 0x014b},
    {0x03c0, 0x0100},
    {0x03c7, 0x012e},
    {0x03cc, 0x0116},
    {0x03cf, 0x012a},
    {0x03d1, 0x0145},
    {0x03d2, 0x014c},
    {0x03d3, 0x0136},
    {0x03d9, 0x0172},
    {0x03dd, 0x0168},
    {0x03de, 0x016a},
    {0x03e0, 0x0101},
    {0x03e7, 0x012f},
    {0x03ec, 0x0117},
    {0x03ef, 0x012b},
    {0x03f1, 0x0146},
    {0x03f2, 0x014d},
    {0x03f3, 0x0137},
    {0x03f9, 0x0173},
    {0x03fd, 0x0169},
    {0x03fe, 0x016b},
    {0x047e, 0x203e},
    {0x04a1, 0x3002},
    {0x04a2, 0x300c},
    {0x04a3, 0x300d},
    {0x04a4, 0x3001},
    {0x04a5, 0x30fb},
    {0x04a6, 0x30f2},
    {0x04a7, 0x30a1},
    {0x04a8, 0x30a3},
    {0x04a9, 0x30a5},
    {0x04aa, 0x30a7},
    {0x04ab, 0x30a9},
    {0x04ac, 0x30e3},
    {0x04ad, 0x30e5},
    {0x04ae, 0x30e7},
    {0x04af, 0x30c3},
    {0x04b0, 0x30fc},
    {0x04b1, 0x30a2},
    {0x04b2, 0x30a4},
    {0x04b3, 0x30a6},
    {0x04b4, 0x30a8},
    {0x04b5, 0x30aa},
    {0x04b6, 0x30ab},
    {0x04b7, 0x30ad},
    {0x04b8, 0x30af},
    {0x04b9, 0x30b1},
    {0x04ba, 0x30b3},
    {0x04bb, 0x30b5},
    {0x04bc, 0x30b7},
    {0x04bd, 0x30b9},
    {0x04be, 0x30bb},
    {0x04bf, 0x30bd},
    {0x04c0, 0x30bf},
    {0x04c1, 0x30c1},
    {0x04c2, 0x30c4},
    {0x04c3, 0x30c6},
    {0x04c4, 0x30c8},
    {0x04c5, 0x30ca},
    {0x04c6, 0x30cb},
    {0x04c7, 0x30cc},
    {0x04c8, 0x30cd},
    {0x04c9, 0x30ce},
    {0x04ca, 0x30cf},
    {0x04cb, 0x30d2},
    {0x04cc, 0x30d5},
    {0x04cd, 0x30d8},
    {0x04ce, 0x30db},
    {0x04cf, 0x30de},
    {0x04d0, 0x30df},
    {0x04d1, 0x30e0},
    {0x04d2, 0x30e1},
    {0x04d3, 0x30e2},
    {0x04d4, 0x30e4},
    {0x04d5, 0x30e6},
    {0x04d6, 0x30e8},
    {0x04d7, 0x30e9},
    {0x04d8, 0x30ea},
    {0x04d9, 0x30eb},
    {0x04da, 0x30ec},
    {0x04db, 0x30ed},
    {0x04dc, 0x30ef},
    {0x04dd, 0x30f3},
    {0x04de, 0x309b},
    {0x04df, 0x309c},
    {0x05ac, 0x060c},
    {0x05bb, 0x061b},
    {0x05bf, 0x061f},
    {0x05c1, 0x0621},
    {0x05c2, 0x0622},
    {0x05c3, 0x0623},
    {0x05c4, 0x0624},
    {0x05c5, 0x0625},
    {0x05c6, 0x0626},
    {0x05c7, 0x0627},
    {0x05c8, 0x0628},
    {0x05c9, 0x0629},
    {0x05ca, 0x062a},
    {0x05cb, 0x062b},
    {0x05cc, 0x062c},
    {0x05cd, 0x062d},
    {0x05ce, 0x062e},
    {0x05cf, 0x062f},
    {0x05d0, 0x0630},
    {0x05d1, 0x0631},
    {0x05d2, 0x0632},
    {0x05d3, 0x0633},
    {0x05d4, 0x0634},
    {0x05d5, 0x0635},
    {0x05d6, 0x0636},
    {0x05d7, 0x0637},
    {0x05d8, 0x0638},
    {0x05d9, 0x0639},
    {0x05da, 0x063a},
    {0x05e0, 0x0640},
    {0x05e1, 0x0641},
    {0x05e2, 0x0642},
    {0x05e3, 0x0643},
    {0x05e4, 0x0644},
    {0x05e5, 0x0645},
    {0x05e6, 0x0646},
    {0x05e7, 0x0647},
    {0x05e8, 0x0648},
    {0x05e9, 0x0649},
    {0x05ea, 0x064a},
    {0x05eb, 0x064b},
    {0x05ec, 0x064c},
    {0x05ed, 0x064d},
    {0x05ee, 0x064e},
    {0x05ef, 0x064f},
    {0x05f0, 0x0650},
    {0x05f1, 0x0651},
    {0x05f2, 0x0652},
    {0x06a1, 0x0452},
    {0x06a2, 0x0453},
    {0x06a3, 0x0451},
    {0x06a4, 0x0454},
    {0x06a5, 0x0455},
    {0x06a6, 0x0456},
    {0x06a7, 0x0457},
    {0x06a8, 0x0458},
    {0x06a9, 0x0459},
    {0x06aa, 0x045a},
    {0x06ab, 0x045b},
    {0x06ac, 0x045c},
    {0x06ae, 0x045e},
    {0x06af, 0x045f},
    {0x06b0, 0x2116},
    {0x06b1, 0x0402},
    {0x06b2, 0x0403},
    {0x06b3, 0x0401},
    {0x06b4, 0x0404},
    {0x06b5, 0x0405},
    {0x06b6, 0x0406},
    {0x06b7, 0x0407},
    {0x06b8, 0x0408},
    {0x06b9, 0x0409},
    {0x06ba, 0x040a},
    {0x06bb, 0x040b},
    {0x06bc, 0x040c},
    {0x06be, 0x040e},
    {0x06bf, 0x040f},
    {0x06c0, 0x044e},
    {0x06c1, 0x0430},
    {0x06c2, 0x0431},
    {0x06c3, 0x0446},
    {0x06c4, 0x0434},
    {0x06c5, 0x0435},
    {0x06c6, 0x0444},
    {0x06c7, 0x0433},
    {0x06c8, 0x0445},
    {0x06c9, 0x0438},
    {0x06ca, 0x0439},
    {0x06cb, 0x043a},
    {0x06cc, 0x043b},
    {0x06cd, 0x043c},
    {0x06ce, 0x043d},
    {0x06cf, 0x043e},
    {0x06d0, 0x043f},
    {0x06d1, 0x044f},
    {0x06d2, 0x0440},
    {0x06d3, 0x0441},
    {0x06d4, 0x0442},
    {0x06d5, 0x0443},
    {0x06d6, 0x0436},
    {0x06d7, 0x0432},
    {0x06d8, 0x044c},
    {0x06d9, 0x044b},
    {0x06da, 0x0437},
    {0x06db, 0x0448},
    {0x06dc, 0x044d},
    {0x06dd, 0x0449},
    {0x06de, 0x0447},
    {0x06df, 0x044a},
    {0x06e0, 0x042e},
    {0x06e1, 0x0410},
    {0x06e2, 0x0411},
    {0x06e3, 0x0426},
    {0x06e4, 0x0414},
    {0x06e5, 0x0415},
    {0x06e6, 0x0424},
    {0x06e7, 0x0413},
    {0x06e8, 0x0425},
    {0x06e9, 0x0418},
    {0x06ea, 0x0419},
    {0x06eb, 0x041a},
    {0x06ec, 0x041b},
    {0x06ed, 0x041c},
    {0x06ee, 0x041d},
    {0x06ef, 0x041e},
    {0x06f0, 0x041f},
    {0x06f1, 0x042f},
    {0x06f2, 0x0420},
    {0x06f3, 0x0421},
    {0x06f4, 0x0422},
    {0x06f5, 0x0423},
    {0x06f6, 0x0416},
    {0x06f7, 0x0412},
    {0x06f8, 0x042c},
    {0x06f9, 0x042b},
    {0x06fa, 0x0417},
    {0x06fb, 0x0428},
    {0x06fc, 0x042d},
    {0x06fd, 0x0429},
    {0x06fe, 0x0427},
    {0x06ff, 0x042a},
    {0x07a1, 0x0386},
    {0x07a2, 0x0388},
    {0x07a3, 0x0389},
    {0x07a4, 0x038a},
    {0x07a5, 0x03aa},
    {0x07a7, 0x038c},
    {0x07a8, 0x038e},
    {0x07a9, 0x03ab},
    {0x07ab, 0x038f},
    {0x07ae, 0x0385},
    {0x07af, 0x2015},
    {0x07b1, 0x03ac},
    {0x07b2, 0x03ad},
    {0x07b3, 0x03ae},
    {0x07b4, 0x03af},
    {0x07b5, 0x03ca},
    {0x07b6, 0x0390},
    {0x07b7, 0x03cc},
    {0x07b8, 0x03cd},
    {0x07b9, 0x03cb},
    {0x07ba, 0x03b0},
    {0x07bb, 0x03ce},
    {0x07c1, 0x0391},
    {0x07c2, 0x0392},
    {0x07c3, 0x0393},
    {0x07c4, 0x0394},
    {0x07c5, 0x0395},
    {0x07c6, 0x0396},
    {0x07c7, 0x0397},
    {0x07c8, 0x0398},
    {0x07c9, 0x0399},
    {0x07ca, 0x039a},
    {0x07cb, 0x039b},
    {0x07cc, 0x039c},
    {0x07cd, 0x039d},
    {0x07ce, 0x039e},
    {0x07cf, 0x039f},
    {0x07d0, 0x03a0},
    {0x07d1, 0x03a1},
    {0x07d2, 0x03a3},
    {0x07d4, 0x03a4},
    {0x07d5, 0x03a5},
    {0x07d6, 0x03a6},
    {0x07d7, 0x03a7},
    {0x07d8, 0x03a8},
    {0x07d9, 0x03a9},
    {0x07e1, 0x03b1},
    {0x07e2, 0x03b2},
    {0x07e3, 0x03b3},
    {0x07e4, 0x03b4},
    {0x07e5, 0x03b5},
    {0x07e6, 0x03b6},
    {0x07e7, 0x03b7},
    {0x07e8, 0x03b8},
    {0x07e9, 0x03b9},
    {0x07ea, 0x03ba},
    {0x07eb, 0x03bb},
    {0x07ec, 0x03bc},
    {0x07ed, 0x03bd},
    {0x07ee, 0x03be},
    {0x07ef, 0x03bf},
    {0x07f0, 0x03c0},
    {0x07f1, 0x03c1},
    {0x07f2, 0x03c3},
    {0x07f3, 0x03c2},
    {0x07f4, 0x03c4},
    {0x07f5, 0x03c5},
    {0x07f6, 0x03c6},
    {0x07f7, 0x03c7},
    {0x07f8, 0x03c8},
    {0x07f9, 0x03c9},
    {0x08a1, 0x23b7},
    {0x08a2, 0x250c},
    {0x08a3, 0x2500},
    {0x08a4, 0x2320},
    {0x08a5, 0x2321},
    {0x08a6, 0x2502},
    {0x08a7, 0x23a1},
    {0x08a8, 0x23a3},
    {0x08a9, 0x23a4},
    {0x08aa, 0x23a6},
    {0x08ab, 0x239b},
    {0x08ac, 0x239d},
    {0x08ad, 0x239e},
    {0x08ae, 0x23a0},
    {0x08af, 0x23a8},
    {0x08b0, 0x23ac},
    {0x08bc, 0x2264},
    {0x08bd, 0x2260},
    {0x08be, 0x2265},
    {0x08bf, 0x222b},
    {0x08c0, 0x2234},
    {0x08c1, 0x221d},
    {0x08c2, 0x221e},
    {0x08c5, 0x2207},
    {0x08c8, 0x223c},
    {0x08c9, 0x2243},
    {0x08cd, 0x21d4},
    {0x08ce, 0x21d2},
    {0x08cf, 0x2261},
    {0x08d6, 0x221a},
    {0x08da, 0x2282},
    {0x08db, 0x2283},
    {0x08dc, 0x2229},
    {0x08dd, 0x222a},
    {0x08de, 0x2227},
    {0x08df, 0x2228},
    {0x08ef, 0x2202},
    {0x08f6, 0x0192},
    {0x08fb, 0x2190},
    {0x08fc, 0x2191},
    {0x08fd, 0x2192},
    {0x08fe, 0x2193},
    {0x09e0, 0x25c6},
    {0x09e1, 0x2592},
    {0x09e2, 0x2409},
    {0x09e3, 0x240c},
    {0x09e4, 0x240d},
    {0x09e5, 0x240a},
    {0x09e8, 0x2424},
    {0x09e9, 0x240b},
    {0x09ea, 0x2518},
    {0x09eb, 0x2510},
    {0x09ec, 0x250c},
    {0x09ed, 0x2514},
    {0x09ee, 0x253c},
    {0x09ef, 0x23ba},
    {0x09f0, 0x23bb},
    {0x09f1, 0x2500},
    {0x09f2, 0x23bc},
    {0x09f3, 0x23bd},
    {0x09f4, 0x251c},
    {0x09f5, 0x2524},
    {0x09f6, 0x2534},
    {0x09f7, 0x252c},
    {0x09f8, 0x2502},
    {0x0aa1, 0x2003},
    {0x0aa2, 0x2002},
    {0x0aa3, 0x2004},
    {0x0aa4, 0x2005},
    {0x0aa5, 0x2007},
    {0x0aa6, 0x2008},
    {0x0aa7, 0x2009},
    {0x0aa8, 0x200a},
    {0x0aa9, 0x2014},
    {0x0aaa, 0x2013},
    {0x0aae, 0x2026},
    {0x0aaf, 0x2025},
    {0x0ab0, 0x2153},
    {0x0ab1, 0x2154},
    {0x0ab2, 0x2155},
    {0x0ab3, 0x2156},
    {0x0ab4, 0x2157},
    {0x0ab5, 0x2158},
    {0x0ab6, 0x2159},
    {0x0ab7, 0x215a},
    {0x0ab8, 0x2105},
    {0x0abb, 0x2012},
    {0x0abc, 0x2329},
    {0x0abe, 0x232a},
    {0x0ac3, 0x215b},
    {0x0ac4, 0x215c},
    {0x0ac5, 0x215d},
    {0x0ac6, 0x215e},
    {0x0ac9, 0x2122},
    {0x0aca, 0x2613},
    {0x0acc, 0x25c1},
    {0x0acd, 0x25b7},
    {0x0ace, 0x25cb},
    {0x0acf, 0x25af},
    {0x0ad0, 0x2018},
    {0x0ad1, 0x2019},
    {0x0ad2, 0x201c},
    {0x0ad3, 0x201d},
    {0x0ad4, 0x211e},
    {0x0ad6, 0x2032},
    {0x0ad7, 0x2033},
    {0x0ad9, 0x271d},
    {0x0adb, 0x25ac},
    {0x0adc, 0x25c0},
    {0x0add, 0x25b6},
    {0x0ade, 0x25cf},
    {0x0adf, 0x25ae},
    {0x0ae0, 0x25e6},
    {0x0ae1, 0x25ab},
    {0x0ae2, 0x25ad},
    {0x0ae3, 0x25b3},
    {0x0ae4, 0x25bd},
    {0x0ae5, 0x2606},
    {0x0ae6, 0x2022},
    {0x0ae7, 0x25aa},
    {0x0ae8, 0x25b2},
    {0x0ae9, 0x25bc},
    {0x0aea, 0x261c},
    {0x0aeb, 0x261e},
    {0x0aec, 0x2663},
    {0x0aed, 0x2666},
    {0x0aee, 0x2665},
    {0x0af0, 0x2720},
    {0x0af1, 0x2020},
    {0x0af2, 0x2021},
    {0x0af3, 0x2713},
    {0x0af4, 0x2717},
    {0x0af5, 0x266f},
    {0x0af6, 0x266d},
    {0x0af7, 0x2642},
    {0x0af8, 0x2640},
    {0x0af9, 0x260e},
    {0x0afa, 0x2315},
    {0x0afb, 0x2117},
    {0x0afc, 0x2038},
    {0x0afd, 0x201a},
    {0x0afe, 0x201e},
    {0x0ba3, 0x003c},
    {0x0ba6, 0x003e},
    {0x0ba8, 0x2228},
    {0x0ba9, 0x2227},
    {0x0bc0, 0x00af},
    {0x0bc2, 0x22a5},
    {0x0bc3, 0x2229},
    {0x0bc4, 0x230a},
    {0x0bc6, 0x005f},
    {0x0bca, 0x2218},
    {0x0bcc, 0x2395},
    {0x0bce, 0x22a4},
    {0x0bcf, 0x25cb},
    {0x0bd3, 0x2308},
    {0x0bd6, 0x222a},
    {0x0bd8, 0x2283},
    {0x0bda, 0x2282},
    {0x0bdc, 0x22a2},
    {0x0bfc, 0x22a3},
    {0x0cdf, 0x2017},
    {0x0ce0, 0x05d0},
    {0x0ce1, 0x05d1},
    {0x0ce2, 0x05d2},
    {0x0ce3, 0x05d3},
    {0x0ce4, 0x05d4},
    {0x0ce5, 0x05d5},
    {0x0ce6, 0x05d6},
    {0x0ce7, 0x05d7},
    {0x0ce8, 0x05d8},
    {0x0ce9, 0x05d9},
    {0x0cea, 0x05da},
    {0x0ceb, 0x05db},
    {0x0cec, 0x05dc},
    {0x0ced, 0x05dd},
    {0x0cee, 0x05de},
    {0x0cef, 0x05df},
    {0x0cf0, 0x05e0},
    {0x0cf1, 0x05e1},
    {0x0cf2, 0x05e2},
    {0x0cf3, 0x05e3},
    {0x0cf4, 0x05e4},
    {0x0cf5, 0x05e5},
    {0x0cf6, 0x05e6},
    {0x0cf7, 0x05e7},
    {0x0cf8, 0x05e8},
    {0x0cf9, 0x05e9},
    {0x0cfa, 0x05ea},
    {0x0da1, 0x0e01},
    {0x0da2, 0x0e02},
    {0x0da3, 0x0e03},
    {0x0da4, 0x0e04},
    {0x0da5, 0x0e05},
    {0x0da6, 0x0e06},
    {0x0da7, 0x0e07},
    {0x0da8, 0x0e08},
    {0x0da9, 0x0e09},
    {0x0daa, 0x0e0a},
    {0x0dab, 0x0e0b},
    {0x0dac, 0x0e0c},
    {0x0dad, 0x0e0d},
    {0x0dae, 0x0e0e},
    {0x0daf, 0x0e0f},
    {0x0db0, 0x0e10},
    {0x0db1, 0x0e11},
    {0x0db2, 0x0e12},
    {0x0db3, 0x0e13},
    {0x0db4, 0x0e14},
    {0x0db5, 0x0e15},
    {0x0db6, 0x0e16},
    {0x0db7, 0x0e17},
    {0x0db8, 0x0e18},
    {0x0db9, 0x0e19},
    {0x0dba, 0x0e1a},
    {0x0dbb, 0x0e1b},
    {0x0dbc, 0x0e1c},
    {0x0dbd, 0x0e1d},
    {0x0dbe, 0x0e1e},
    {0x0dbf, 0x0e1f},
    {0x0dc0, 0x0e20},
    {0x0dc1, 0x0e21},
    {0x0dc2, 0x0e22},
    {0x0dc3, 0x0e23},
    {0x0dc4, 0x0e24},
    {0x0dc5, 0x0e25},
    {0x0dc6, 0x0e26},
    {0x0dc7, 0x0e27},
    {0x0dc8, 0x0e28},
    {0x0dc9, 0x0e29},
    {0x0dca, 0x0e2a},
    {0x0dcb, 0x0e2b},
    {0x0dcc, 0x0e2c},
    {0x0dcd, 0x0e2d},
    {0x0dce, 0x0e2e},
    {0x0dcf, 0x0e2f},
    {0x0dd0, 0x0e30},
    {0x0dd1, 0x0e31},
    {0x0dd2, 0x0e32},
    {0x0dd3, 0x0e33},
    {0x0dd4, 0x0e34},
    {0x0dd5, 0x0e35},
    {0x0dd6, 0x0e36},
    {0x0dd7, 0x0e37},
    {0x0dd8, 0x0e38},
    {0x0dd9, 0x0e39},
    {0x0dda, 0x0e3a},
    {0x0ddf, 0x0e3f},
    {0x0de0, 0x0e40},
    {0x0de1, 0x0e41},
    {0x0de2, 0x0e42},
    {0x0de3, 0x0e43},
    {0x0de4, 0x0e44},
    {0x0de5, 0x0e45},
    {0x0de6, 0x0e46},
    {0x0de7, 0x0e47},
    {0x0de8, 0x0e48},
    {0x0de9, 0x0e49},
    {0x0dea, 0x0e4a},
    {0x0deb, 0x0e4b},
    {0x0dec, 0x0e4c},
    {0x0ded, 0x0e4d},
    {0x0df0, 0x0e50},
    {0x0df1, 0x0e51},
    {0x0df2, 0x0e52},
    {0x0df3, 0x0e53},
    {0x0df4, 0x0e54},
    {0x0df5, 0x0e55},
    {0x0df6, 0x0e56},
    {0x0df7, 0x0e57},
    {0x0df8, 0x0e58},
    {0x0df9, 0x0e59},
    {0x0ea1, 0x3131},
    {0x0ea2, 0x3132},
    {0x0ea3, 0x3133},
    {0x0ea4, 0x3134},
    {0x0ea5, 0x3135},
    {0x0ea6, 0x3136},
    {0x0ea7, 0x3137},
    {0x0ea8, 0x3138},
    {0x0ea9, 0x3139},
    {0x0eaa, 0x313a},
    {0x0eab, 0x313b},
    {0x0eac, 0x313c},
    {0x0ead, 0x313d},
    {0x0eae, 0x313e},
    {0x0eaf, 0x313f},
    {0x0eb0, 0x3140},
    {0x0eb1, 0x3141},
    {0x0eb2, 0x3142},
    {0x0eb3, 0x3143},
    {0x0eb4, 0x3144},
    {0x0eb5, 0x3145},
    {0x0eb6, 0x3146},
    {0x0eb7, 0x3147},
    {0x0eb8, 0x3148},
    {0x0eb9, 0x3149},
    {0x0eba, 0x314a},
    {0x0ebb, 0x314b},
    {0x0ebc, 0x314c},
    {0x0ebd, 0x314d},
    {0x0ebe, 0x314e},
    {0x0ebf, 0x314f},
    {0x0ec0, 0x3150},
    {0x0ec1, 0x3151},
    {0x0ec2, 0x3152},
    {0x0ec3, 0x3153},
    {0x0ec4, 0x3154},
    {0x0ec5, 0x3155},
    {0x0ec6, 0x3156},
    {0x0ec7, 0x3157},
    {0x0ec8, 0x3158},
    {0x0ec9, 0x3159},
    {0x0eca, 0x315a},
    {0x0ecb, 0x315b},
    {0x0ecc, 0x315c},
    {0x0ecd, 0x315d},
    {0x0ece, 0x315e},
    {0x0ecf, 0x315f},
    {0x0ed0, 0x3160},
    {0x0ed1, 0x3161},
    {0x0ed2, 0x3162},
    {0x0ed3, 0x3163},
    {0x0ed4, 0x11a8},
    {0x0ed5, 0x11a9},
    {0x0ed6, 0x11aa},
    {0x0ed7, 0x11ab},
    {0x0ed8, 0x11ac},
    {0x0ed9, 0x11ad},
    {0x0eda, 0x11ae},
    {0x0edb, 0x11af},
    {0x0edc, 0x11b0},
    {0x0edd, 0x11b1},
    {0x0ede, 0x11b2},
    {0x0edf, 0x11b3},
    {0x0ee0, 0x11b4},
    {0x0ee1, 0x11b5},
    {0x0ee2, 0x11b6},
    {0x0ee3, 0x11b7},
    {0x0ee4, 0x11b8},
    {0x0ee5, 0x11b9},
    {0x0ee6, 0x11ba},
    {0x0ee7, 0x11bb},
    {0x0ee8, 0x11bc},
    {0x0ee9, 0x11bd},
    {0x0eea, 0x11be},
    {0x0eeb, 0x11bf},
    {0x0eec, 0x11c0},
    {0x0eed, 0x11c1},
    {0x0eee, 0x11c2},
    {0x0eef, 0x316d},
    {0x0ef0, 0x3171},
    {0x0ef1, 0x3178},
    {0x0ef2, 0x317f},
    {0x0ef3, 0x3181},
    {0x0ef4, 0x3184},
    {0x0ef5, 0x3186},
    {0x0ef6, 0x318d},
    {0x0ef7, 0x318e},
    {0x0ef8, 0x11eb},
    {0x0ef9, 0x11f0},
    {0x0efa, 0x11f9},
    {0x0eff, 0x20a9},
    {0x13a4, 0x20ac},
    {0x13bc, 0x0152},
    {0x13bd, 0x0153},
    {0x13be, 0x0178},
    {0x20ac, 0x20ac},
    {0xfe50, '`'},
    {0xfe51, 0x00b4},
    {0xfe52, '^'},
    {0xfe53, '~'},
    {0xfe54, 0x00af},
    {0xfe55, 0x02d8},
    {0xfe56, 0x02d9},
    {0xfe57, 0x00a8},
    {0xfe58, 0x02da},
    {0xfe59, 0x02dd},
    {0xfe5a, 0x02c7},
    {0xfe5b, 0x00b8},
    {0xfe5c, 0x02db},
    {0xfe5d, 0x037a},
    {0xfe5e, 0x309b},
    {0xfe5f, 0x309c},
    {0xfe63, '/'},
    {0xfe64, 0x02bc},
    {0xfe65, 0x02bd},
    {0xfe66, 0x02f5},
    {0xfe67, 0x02f3},
    {0xfe68, 0x02cd},
    {0xfe69, 0xa788},
    {0xfe6a, 0x02f7},
    {0xfe6e, ','},
    {0xfe6f, 0x00a4},
    {0xfe80, 'a'}, /* XK_dead_a */
    {0xfe81, 'A'}, /* XK_dead_A */
    {0xfe82, 'e'}, /* XK_dead_e */
    {0xfe83, 'E'}, /* XK_dead_E */
    {0xfe84, 'i'}, /* XK_dead_i */
    {0xfe85, 'I'}, /* XK_dead_I */
    {0xfe86, 'o'}, /* XK_dead_o */
    {0xfe87, 'O'}, /* XK_dead_O */
    {0xfe88, 'u'}, /* XK_dead_u */
    {0xfe89, 'U'}, /* XK_dead_U */
    {0xfe8a, 0x0259},
    {0xfe8b, 0x018f},
    {0xfe8c, 0x00b5},
    {0xfe90, '_'},
    {0xfe91, 0x02c8},
    {0xfe92, 0x02cc},
    {0xff80 /*XKB_KEY_KP_Space*/, ' '},
    {0xff95 /*XKB_KEY_KP_7*/, 0x0037},
    {0xff96 /*XKB_KEY_KP_4*/, 0x0034},
    {0xff97 /*XKB_KEY_KP_8*/, 0x0038},
    {0xff98 /*XKB_KEY_KP_6*/, 0x0036},
    {0xff99 /*XKB_KEY_KP_2*/, 0x0032},
    {0xff9a /*XKB_KEY_KP_9*/, 0x0039},
    {0xff9b /*XKB_KEY_KP_3*/, 0x0033},
    {0xff9c /*XKB_KEY_KP_1*/, 0x0031},
    {0xff9d /*XKB_KEY_KP_5*/, 0x0035},
    {0xff9e /*XKB_KEY_KP_0*/, 0x0030},
    {0xffaa /*XKB_KEY_KP_Multiply*/, '*'},
    {0xffab /*XKB_KEY_KP_Add*/, '+'},
    {0xffac /*XKB_KEY_KP_Separator*/, ','},
    {0xffad /*XKB_KEY_KP_Subtract*/, '-'},
    {0xffae /*XKB_KEY_KP_Decimal*/, '.'},
    {0xffaf /*XKB_KEY_KP_Divide*/, '/'},
    {0xffb0 /*XKB_KEY_KP_0*/, 0x0030},
    {0xffb1 /*XKB_KEY_KP_1*/, 0x0031},
    {0xffb2 /*XKB_KEY_KP_2*/, 0x0032},
    {0xffb3 /*XKB_KEY_KP_3*/, 0x0033},
    {0xffb4 /*XKB_KEY_KP_4*/, 0x0034},
    {0xffb5 /*XKB_KEY_KP_5*/, 0x0035},
    {0xffb6 /*XKB_KEY_KP_6*/, 0x0036},
    {0xffb7 /*XKB_KEY_KP_7*/, 0x0037},
    {0xffb8 /*XKB_KEY_KP_8*/, 0x0038},
    {0xffb9 /*XKB_KEY_KP_9*/, 0x0039},
    {0xffbd /*XKB_KEY_KP_Equal*/, '='}};

_WND_PRIVATE int _wnd_x11_error_handler(Display *display, XErrorEvent *event) {
    _WND_UNUSED(display);
    _wnd.x11.error_code = event->error_code;
    return 0;
}

_WND_PRIVATE void _wnd_x11_grab_error_handler(void) {
    _wnd.x11.error_code = Success;
    XSetErrorHandler(_wnd_x11_error_handler);
}

_WND_PRIVATE void _wnd_x11_release_error_handler(void) {
    XSync(_wnd.x11.display, False);
    XSetErrorHandler(NULL);
}

_WND_PRIVATE void _wnd_x11_init_extensions(void) {
    _wnd.x11.UTF8_STRING = XInternAtom(_wnd.x11.display, "UTF8_STRING", False);
    _wnd.x11.WM_PROTOCOLS = XInternAtom(_wnd.x11.display, "WM_PROTOCOLS", False);
    _wnd.x11.WM_DELETE_WINDOW = XInternAtom(_wnd.x11.display, "WM_DELETE_WINDOW", False);
    _wnd.x11.WM_STATE = XInternAtom(_wnd.x11.display, "WM_STATE", False);
    _wnd.x11.NET_WM_NAME = XInternAtom(_wnd.x11.display, "_NET_WM_NAME", False);
    _wnd.x11.NET_WM_ICON_NAME = XInternAtom(_wnd.x11.display, "_NET_WM_ICON_NAME", False);
    _wnd.x11.NET_WM_STATE = XInternAtom(_wnd.x11.display, "_NET_WM_STATE", False);
    _wnd.x11.NET_WM_STATE_FULLSCREEN = XInternAtom(_wnd.x11.display, "_NET_WM_STATE_FULLSCREEN", False);
    _wnd.x11.CLIPBOARD = XInternAtom(_wnd.x11.display, "CLIPBOARD", False);
    _wnd.x11.TARGETS = XInternAtom(_wnd.x11.display, "TARGETS", False);

    /* check Xi extension for raw mouse input */
    if (XQueryExtension(_wnd.x11.display, "XInputExtension", &_wnd.x11.xi.major_opcode, &_wnd.x11.xi.event_base, &_wnd.x11.xi.error_base)) {
        _wnd.x11.xi.major = 2;
        _wnd.x11.xi.minor = 0;
        if (XIQueryVersion(_wnd.x11.display, &_wnd.x11.xi.major, &_wnd.x11.xi.minor) == Success) {
            _wnd.x11.xi.available = true;
        }
    }
}

// translate the X11 KeySyms for a key to wnd key code
// NOTE: this is only used as a fallback, in case the XBK method fails
//       it is layout-dependent and will fail partially on most non-US layouts.
//
_WND_PRIVATE wnd_keycode _wnd_x11_translate_keysyms(const KeySym *keysyms, int width) {
    if (width > 1) {
        switch (keysyms[1]) {
        case XK_KP_0:
            return WND_KEYCODE_KP_0;
        case XK_KP_1:
            return WND_KEYCODE_KP_1;
        case XK_KP_2:
            return WND_KEYCODE_KP_2;
        case XK_KP_3:
            return WND_KEYCODE_KP_3;
        case XK_KP_4:
            return WND_KEYCODE_KP_4;
        case XK_KP_5:
            return WND_KEYCODE_KP_5;
        case XK_KP_6:
            return WND_KEYCODE_KP_6;
        case XK_KP_7:
            return WND_KEYCODE_KP_7;
        case XK_KP_8:
            return WND_KEYCODE_KP_8;
        case XK_KP_9:
            return WND_KEYCODE_KP_9;
        case XK_KP_Separator:
        case XK_KP_Decimal:
            return WND_KEYCODE_KP_DECIMAL;
        case XK_KP_Equal:
            return WND_KEYCODE_KP_EQUAL;
        case XK_KP_Enter:
            return WND_KEYCODE_KP_ENTER;
        default:
            break;
        }
    }

    switch (keysyms[0]) {
    case XK_Escape:
        return WND_KEYCODE_ESCAPE;
    case XK_Tab:
        return WND_KEYCODE_TAB;
    case XK_Shift_L:
        return WND_KEYCODE_LEFT_SHIFT;
    case XK_Shift_R:
        return WND_KEYCODE_RIGHT_SHIFT;
    case XK_Control_L:
        return WND_KEYCODE_LEFT_CONTROL;
    case XK_Control_R:
        return WND_KEYCODE_RIGHT_CONTROL;
    case XK_Meta_L:
    case XK_Alt_L:
        return WND_KEYCODE_LEFT_ALT;
    case XK_Mode_switch: // Mapped to Alt_R on many keyboards
    case XK_ISO_Level3_Shift: // AltGr on at least some machines
    case XK_Meta_R:
    case XK_Alt_R:
        return WND_KEYCODE_RIGHT_ALT;
    case XK_Super_L:
        return WND_KEYCODE_LEFT_SUPER;
    case XK_Super_R:
        return WND_KEYCODE_RIGHT_SUPER;
    case XK_Menu:
        return WND_KEYCODE_MENU;
    case XK_Num_Lock:
        return WND_KEYCODE_NUM_LOCK;
    case XK_Caps_Lock:
        return WND_KEYCODE_CAPS_LOCK;
    case XK_Print:
        return WND_KEYCODE_PRINT_SCREEN;
    case XK_Scroll_Lock:
        return WND_KEYCODE_SCROLL_LOCK;
    case XK_Pause:
        return WND_KEYCODE_PAUSE;
    case XK_Delete:
        return WND_KEYCODE_DELETE;
    case XK_BackSpace:
        return WND_KEYCODE_BACKSPACE;
    case XK_Return:
        return WND_KEYCODE_ENTER;
    case XK_Home:
        return WND_KEYCODE_HOME;
    case XK_End:
        return WND_KEYCODE_END;
    case XK_Page_Up:
        return WND_KEYCODE_PAGE_UP;
    case XK_Page_Down:
        return WND_KEYCODE_PAGE_DOWN;
    case XK_Insert:
        return WND_KEYCODE_INSERT;
    case XK_Left:
        return WND_KEYCODE_LEFT;
    case XK_Right:
        return WND_KEYCODE_RIGHT;
    case XK_Down:
        return WND_KEYCODE_DOWN;
    case XK_Up:
        return WND_KEYCODE_UP;
    case XK_F1:
        return WND_KEYCODE_F1;
    case XK_F2:
        return WND_KEYCODE_F2;
    case XK_F3:
        return WND_KEYCODE_F3;
    case XK_F4:
        return WND_KEYCODE_F4;
    case XK_F5:
        return WND_KEYCODE_F5;
    case XK_F6:
        return WND_KEYCODE_F6;
    case XK_F7:
        return WND_KEYCODE_F7;
    case XK_F8:
        return WND_KEYCODE_F8;
    case XK_F9:
        return WND_KEYCODE_F9;
    case XK_F10:
        return WND_KEYCODE_F10;
    case XK_F11:
        return WND_KEYCODE_F11;
    case XK_F12:
        return WND_KEYCODE_F12;
    case XK_F13:
        return WND_KEYCODE_F13;
    case XK_F14:
        return WND_KEYCODE_F14;
    case XK_F15:
        return WND_KEYCODE_F15;
    case XK_F16:
        return WND_KEYCODE_F16;
    case XK_F17:
        return WND_KEYCODE_F17;
    case XK_F18:
        return WND_KEYCODE_F18;
    case XK_F19:
        return WND_KEYCODE_F19;
    case XK_F20:
        return WND_KEYCODE_F20;
    case XK_F21:
        return WND_KEYCODE_F21;
    case XK_F22:
        return WND_KEYCODE_F22;
    case XK_F23:
        return WND_KEYCODE_F23;
    case XK_F24:
        return WND_KEYCODE_F24;
    case XK_F25:
        return WND_KEYCODE_F25;

    // numeric keypad
    case XK_KP_Divide:
        return WND_KEYCODE_KP_DIVIDE;
    case XK_KP_Multiply:
        return WND_KEYCODE_KP_MULTIPLY;
    case XK_KP_Subtract:
        return WND_KEYCODE_KP_SUBTRACT;
    case XK_KP_Add:
        return WND_KEYCODE_KP_ADD;

    // these should have been detected in secondary keysym test above!
    case XK_KP_Insert:
        return WND_KEYCODE_KP_0;
    case XK_KP_End:
        return WND_KEYCODE_KP_1;
    case XK_KP_Down:
        return WND_KEYCODE_KP_2;
    case XK_KP_Page_Down:
        return WND_KEYCODE_KP_3;
    case XK_KP_Left:
        return WND_KEYCODE_KP_4;
    case XK_KP_Right:
        return WND_KEYCODE_KP_6;
    case XK_KP_Home:
        return WND_KEYCODE_KP_7;
    case XK_KP_Up:
        return WND_KEYCODE_KP_8;
    case XK_KP_Page_Up:
        return WND_KEYCODE_KP_9;
    case XK_KP_Delete:
        return WND_KEYCODE_KP_DECIMAL;
    case XK_KP_Equal:
        return WND_KEYCODE_KP_EQUAL;
    case XK_KP_Enter:
        return WND_KEYCODE_KP_ENTER;

    // last resort: Check for printable keys (should not happen if the XKB
    // extension is available). This will give a layout dependent mapping
    // (which is wrong, and we may miss some keys, especially on non-US
    // keyboards), but it's better than nothing...
    case XK_a:
        return WND_KEYCODE_A;
    case XK_b:
        return WND_KEYCODE_B;
    case XK_c:
        return WND_KEYCODE_C;
    case XK_d:
        return WND_KEYCODE_D;
    case XK_e:
        return WND_KEYCODE_E;
    case XK_f:
        return WND_KEYCODE_F;
    case XK_g:
        return WND_KEYCODE_G;
    case XK_h:
        return WND_KEYCODE_H;
    case XK_i:
        return WND_KEYCODE_I;
    case XK_j:
        return WND_KEYCODE_J;
    case XK_k:
        return WND_KEYCODE_K;
    case XK_l:
        return WND_KEYCODE_L;
    case XK_m:
        return WND_KEYCODE_M;
    case XK_n:
        return WND_KEYCODE_N;
    case XK_o:
        return WND_KEYCODE_O;
    case XK_p:
        return WND_KEYCODE_P;
    case XK_q:
        return WND_KEYCODE_Q;
    case XK_r:
        return WND_KEYCODE_R;
    case XK_s:
        return WND_KEYCODE_S;
    case XK_t:
        return WND_KEYCODE_T;
    case XK_u:
        return WND_KEYCODE_U;
    case XK_v:
        return WND_KEYCODE_V;
    case XK_w:
        return WND_KEYCODE_W;
    case XK_x:
        return WND_KEYCODE_X;
    case XK_y:
        return WND_KEYCODE_Y;
    case XK_z:
        return WND_KEYCODE_Z;
    case XK_1:
        return WND_KEYCODE_1;
    case XK_2:
        return WND_KEYCODE_2;
    case XK_3:
        return WND_KEYCODE_3;
    case XK_4:
        return WND_KEYCODE_4;
    case XK_5:
        return WND_KEYCODE_5;
    case XK_6:
        return WND_KEYCODE_6;
    case XK_7:
        return WND_KEYCODE_7;
    case XK_8:
        return WND_KEYCODE_8;
    case XK_9:
        return WND_KEYCODE_9;
    case XK_0:
        return WND_KEYCODE_0;
    case XK_space:
        return WND_KEYCODE_SPACE;
    case XK_minus:
        return WND_KEYCODE_MINUS;
    case XK_equal:
        return WND_KEYCODE_EQUAL;
    case XK_bracketleft:
        return WND_KEYCODE_LEFT_BRACKET;
    case XK_bracketright:
        return WND_KEYCODE_RIGHT_BRACKET;
    case XK_backslash:
        return WND_KEYCODE_BACKSLASH;
    case XK_semicolon:
        return WND_KEYCODE_SEMICOLON;
    case XK_apostrophe:
        return WND_KEYCODE_APOSTROPHE;
    case XK_grave:
        return WND_KEYCODE_GRAVE_ACCENT;
    case XK_comma:
        return WND_KEYCODE_COMMA;
    case XK_period:
        return WND_KEYCODE_PERIOD;
    case XK_slash:
        return WND_KEYCODE_SLASH;
    case XK_less:
        return WND_KEYCODE_WORLD_1; // At least in some layouts...
    default:
        break;
    }

    // no matching translation was found
    return WND_KEYCODE_INVALID;
}

// setup dynamic keycode/scancode mapping tables, this is required
// for getting layout-independent keycodes on X11.
//
// see GLFW x11_init.c/createKeyTables()
_WND_PRIVATE void _wnd_x11_init_keytable(void) {
    for (int i = 0; i < WND_MAX_KEYCODES; i++) {
        _wnd.keycodes[i] = WND_KEYCODE_INVALID;
    }
    // use XKB to determine physical key locations independently of the current keyboard layout
    XkbDescPtr desc = XkbGetMap(_wnd.x11.display, 0, XkbUseCoreKbd);
    WND_ASSERT(desc);
    XkbGetNames(_wnd.x11.display, XkbKeyNamesMask | XkbKeyAliasesMask, desc);

    const int scancode_min = desc->min_key_code;
    const int scancode_max = desc->max_key_code;

    const struct {
        wnd_keycode key;
        const char *name;
    } keymap[] = {
        {WND_KEYCODE_GRAVE_ACCENT, "TLDE"},
        {WND_KEYCODE_1, "AE01"},
        {WND_KEYCODE_2, "AE02"},
        {WND_KEYCODE_3, "AE03"},
        {WND_KEYCODE_4, "AE04"},
        {WND_KEYCODE_5, "AE05"},
        {WND_KEYCODE_6, "AE06"},
        {WND_KEYCODE_7, "AE07"},
        {WND_KEYCODE_8, "AE08"},
        {WND_KEYCODE_9, "AE09"},
        {WND_KEYCODE_0, "AE10"},
        {WND_KEYCODE_MINUS, "AE11"},
        {WND_KEYCODE_EQUAL, "AE12"},
        {WND_KEYCODE_Q, "AD01"},
        {WND_KEYCODE_W, "AD02"},
        {WND_KEYCODE_E, "AD03"},
        {WND_KEYCODE_R, "AD04"},
        {WND_KEYCODE_T, "AD05"},
        {WND_KEYCODE_Y, "AD06"},
        {WND_KEYCODE_U, "AD07"},
        {WND_KEYCODE_I, "AD08"},
        {WND_KEYCODE_O, "AD09"},
        {WND_KEYCODE_P, "AD10"},
        {WND_KEYCODE_LEFT_BRACKET, "AD11"},
        {WND_KEYCODE_RIGHT_BRACKET, "AD12"},
        {WND_KEYCODE_A, "AC01"},
        {WND_KEYCODE_S, "AC02"},
        {WND_KEYCODE_D, "AC03"},
        {WND_KEYCODE_F, "AC04"},
        {WND_KEYCODE_G, "AC05"},
        {WND_KEYCODE_H, "AC06"},
        {WND_KEYCODE_J, "AC07"},
        {WND_KEYCODE_K, "AC08"},
        {WND_KEYCODE_L, "AC09"},
        {WND_KEYCODE_SEMICOLON, "AC10"},
        {WND_KEYCODE_APOSTROPHE, "AC11"},
        {WND_KEYCODE_Z, "AB01"},
        {WND_KEYCODE_X, "AB02"},
        {WND_KEYCODE_C, "AB03"},
        {WND_KEYCODE_V, "AB04"},
        {WND_KEYCODE_B, "AB05"},
        {WND_KEYCODE_N, "AB06"},
        {WND_KEYCODE_M, "AB07"},
        {WND_KEYCODE_COMMA, "AB08"},
        {WND_KEYCODE_PERIOD, "AB09"},
        {WND_KEYCODE_SLASH, "AB10"},
        {WND_KEYCODE_BACKSLASH, "BKSL"},
        {WND_KEYCODE_WORLD_1, "LSGT"},
        {WND_KEYCODE_SPACE, "SPCE"},
        {WND_KEYCODE_ESCAPE, "ESC"},
        {WND_KEYCODE_ENTER, "RTRN"},
        {WND_KEYCODE_TAB, "TAB"},
        {WND_KEYCODE_BACKSPACE, "BKSP"},
        {WND_KEYCODE_INSERT, "INS"},
        {WND_KEYCODE_DELETE, "DELE"},
        {WND_KEYCODE_RIGHT, "RGHT"},
        {WND_KEYCODE_LEFT, "LEFT"},
        {WND_KEYCODE_DOWN, "DOWN"},
        {WND_KEYCODE_UP, "UP"},
        {WND_KEYCODE_PAGE_UP, "PGUP"},
        {WND_KEYCODE_PAGE_DOWN, "PGDN"},
        {WND_KEYCODE_HOME, "HOME"},
        {WND_KEYCODE_END, "END"},
        {WND_KEYCODE_CAPS_LOCK, "CAPS"},
        {WND_KEYCODE_SCROLL_LOCK, "SCLK"},
        {WND_KEYCODE_NUM_LOCK, "NMLK"},
        {WND_KEYCODE_PRINT_SCREEN, "PRSC"},
        {WND_KEYCODE_PAUSE, "PAUS"},
        {WND_KEYCODE_F1, "FK01"},
        {WND_KEYCODE_F2, "FK02"},
        {WND_KEYCODE_F3, "FK03"},
        {WND_KEYCODE_F4, "FK04"},
        {WND_KEYCODE_F5, "FK05"},
        {WND_KEYCODE_F6, "FK06"},
        {WND_KEYCODE_F7, "FK07"},
        {WND_KEYCODE_F8, "FK08"},
        {WND_KEYCODE_F9, "FK09"},
        {WND_KEYCODE_F10, "FK10"},
        {WND_KEYCODE_F11, "FK11"},
        {WND_KEYCODE_F12, "FK12"},
        {WND_KEYCODE_F13, "FK13"},
        {WND_KEYCODE_F14, "FK14"},
        {WND_KEYCODE_F15, "FK15"},
        {WND_KEYCODE_F16, "FK16"},
        {WND_KEYCODE_F17, "FK17"},
        {WND_KEYCODE_F18, "FK18"},
        {WND_KEYCODE_F19, "FK19"},
        {WND_KEYCODE_F20, "FK20"},
        {WND_KEYCODE_F21, "FK21"},
        {WND_KEYCODE_F22, "FK22"},
        {WND_KEYCODE_F23, "FK23"},
        {WND_KEYCODE_F24, "FK24"},
        {WND_KEYCODE_F25, "FK25"},
        {WND_KEYCODE_KP_0, "KP0"},
        {WND_KEYCODE_KP_1, "KP1"},
        {WND_KEYCODE_KP_2, "KP2"},
        {WND_KEYCODE_KP_3, "KP3"},
        {WND_KEYCODE_KP_4, "KP4"},
        {WND_KEYCODE_KP_5, "KP5"},
        {WND_KEYCODE_KP_6, "KP6"},
        {WND_KEYCODE_KP_7, "KP7"},
        {WND_KEYCODE_KP_8, "KP8"},
        {WND_KEYCODE_KP_9, "KP9"},
        {WND_KEYCODE_KP_DECIMAL, "KPDL"},
        {WND_KEYCODE_KP_DIVIDE, "KPDV"},
        {WND_KEYCODE_KP_MULTIPLY, "KPMU"},
        {WND_KEYCODE_KP_SUBTRACT, "KPSU"},
        {WND_KEYCODE_KP_ADD, "KPAD"},
        {WND_KEYCODE_KP_ENTER, "KPEN"},
        {WND_KEYCODE_KP_EQUAL, "KPEQ"},
        {WND_KEYCODE_LEFT_SHIFT, "LFSH"},
        {WND_KEYCODE_LEFT_CONTROL, "LCTL"},
        {WND_KEYCODE_LEFT_ALT, "LALT"},
        {WND_KEYCODE_LEFT_SUPER, "LWIN"},
        {WND_KEYCODE_RIGHT_SHIFT, "RTSH"},
        {WND_KEYCODE_RIGHT_CONTROL, "RCTL"},
        {WND_KEYCODE_RIGHT_ALT, "RALT"},
        {WND_KEYCODE_RIGHT_ALT, "LVL3"},
        {WND_KEYCODE_RIGHT_ALT, "MDSW"},
        {WND_KEYCODE_RIGHT_SUPER, "RWIN"},
        {WND_KEYCODE_MENU, "MENU"}};

    const int num_keymap_items = (int)(sizeof(keymap) / sizeof(keymap[0]));

    // find X11 keycode to wnd key code mapping
    for (int scancode = scancode_min; scancode <= scancode_max; scancode++) {
        wnd_keycode key = WND_KEYCODE_INVALID;
        for (int i = 0; i < num_keymap_items; i++) {
            if (strncmp(desc->names->keys[scancode].name, keymap[i].name, XkbKeyNameLength) == 0) {
                key = keymap[i].key;
                break;
            }
        }

        // fall back to key aliases in case the key name did not match
        for (int i = 0; i < desc->names->num_key_aliases; i++) {
            if (key != WND_KEYCODE_INVALID) {
                break;
            }
            if (strncmp(desc->names->key_aliases[i].real, desc->names->keys[scancode].name, XkbKeyNameLength) != 0) {
                continue;
            }
            for (int j = 0; j < num_keymap_items; j++) {
                if (strncmp(desc->names->key_aliases[i].alias, keymap[j].name, XkbKeyNameLength) == 0) {
                    key = keymap[j].key;
                    break;
                }
            }
        }
        _wnd.keycodes[scancode] = key;
    }
    XkbFreeNames(desc, XkbKeyNamesMask, True);
    XkbFreeKeyboard(desc, 0, True);

    int width = 0;
    KeySym *keysyms = XGetKeyboardMapping(_wnd.x11.display, scancode_min, scancode_max - scancode_min + 1, &width);
    for (int scancode = scancode_min; scancode <= scancode_max; scancode++) {
        // translate untranslated key codes using the traditional X11 KeySym lookups
        if (_wnd.keycodes[scancode] == WND_KEYCODE_INVALID) {
            const size_t base = (size_t)((scancode - scancode_min) * width);
            _wnd.keycodes[scancode] = _wnd_x11_translate_keysyms(&keysyms[base], width);
        }
    }
    XFree(keysyms);
}

_WND_PRIVATE void _wnd_x11_query_system_dpi(void) {
    /* from GLFW:

       NOTE: Default to the display-wide DPI as we don't currently have a policy
             for which monitor a window is considered to be on

        _wnd.x11.dpi = DisplayWidth(_wnd.x11.display, _wnd.x11.screen) *
                        25.4f / DisplayWidthMM(_wnd.x11.display, _wnd.x11.screen);

       NOTE: Basing the scale on Xft.dpi where available should provide the most
             consistent user experience (matches Qt, Gtk, etc), although not
             always the most accurate one
    */
    bool dpi_ok = false;
    char *rms = XResourceManagerString(_wnd.x11.display);
    if (rms) {
        XrmDatabase db = XrmGetStringDatabase(rms);
        if (db) {
            XrmValue value;
            char *type = NULL;
            if (XrmGetResource(db, "Xft.dpi", "Xft.Dpi", &type, &value)) {
                if (type && strcmp(type, "String") == 0) {
                    _wnd.x11.dpi = atof(value.addr);
                    dpi_ok = true;
                }
            }
            XrmDestroyDatabase(db);
        }
    }
    // fallback if querying DPI had failed: assume the standard DPI 96.0f
    if (!dpi_ok) {
        _wnd.x11.dpi = 96.0f;
        _WND_WARN(LINUX_X11_QUERY_SYSTEM_DPI_FAILED);
    }
}

_WND_PRIVATE void _wnd_x11_send_event(Atom type, int a, int b, int c, int d, int e) {
    _WND_STRUCT(XEvent, event);
    event.type = ClientMessage;
    event.xclient.window = _wnd.x11.window;
    event.xclient.format = 32;
    event.xclient.message_type = type;
    event.xclient.data.l[0] = a;
    event.xclient.data.l[1] = b;
    event.xclient.data.l[2] = c;
    event.xclient.data.l[3] = d;
    event.xclient.data.l[4] = e;

    XSendEvent(_wnd.x11.display, _wnd.x11.root,
               False,
               SubstructureNotifyMask | SubstructureRedirectMask,
               &event);
}

_WND_PRIVATE bool _wnd_x11_wait_for_event(int event_type, double timeout_sec, XEvent *out_event) {
    _wnd_timestamp_t ts;
    _wnd_timestamp_init(&ts);
    while (!XCheckTypedWindowEvent(_wnd.x11.display, _wnd.x11.window, event_type, out_event)) {
        const double remaining = timeout_sec - _wnd_timestamp_now(&ts);
        if (remaining <= 0.0) {
            return false;
        }
        struct pollfd fd = {ConnectionNumber(_wnd.x11.display), POLLIN, 0};
        // Check the queue even if the process is scheduled after the deadline.
        poll(&fd, 1, (int)ceil(remaining * 1000.0));
    }
    return true;
}

_WND_PRIVATE void _wnd_x11_app_event(wnd_event_type type) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE void _wnd_x11_update_dimensions(int x11_window_width, int x11_window_height) {
    const bool resized = _wnd.framebuffer_width != x11_window_width || _wnd.framebuffer_height != x11_window_height;
    // NOTE: do *NOT* use _wnd.dpi_scale for the window scale
    const float window_scale = _wnd.x11.dpi / 96.0f;
    _wnd.window_width = _wnd_roundf_gzero(x11_window_width / window_scale);
    _wnd.window_height = _wnd_roundf_gzero(x11_window_height / window_scale);
    // This layer owns the native window, not a renderer's swapchain. Both GL
    // and Vulkan clients need the actual X11 pixel extent before their frame.
    _wnd.framebuffer_width = x11_window_width;
    _wnd.framebuffer_height = x11_window_height;
    if (resized) {
        _wnd_x11_app_event(WND_EVENTTYPE_RESIZED);
    }
}

_WND_PRIVATE void _wnd_x11_update_dimensions_from_window_size(void) {
    XWindowAttributes attribs;
    XGetWindowAttributes(_wnd.x11.display, _wnd.x11.window, &attribs);
    _wnd_x11_update_dimensions(attribs.width, attribs.height);
}

_WND_PRIVATE void _wnd_x11_set_fullscreen(bool enable) {
    /* NOTE: this function must be called after XMapWindow (which happens in _wnd_x11_show_window()) */
    if (_wnd.x11.NET_WM_STATE && _wnd.x11.NET_WM_STATE_FULLSCREEN) {
        if (enable) {
            const int _NET_WM_STATE_ADD = 1;
            _wnd_x11_send_event(_wnd.x11.NET_WM_STATE,
                                _NET_WM_STATE_ADD,
                                _wnd.x11.NET_WM_STATE_FULLSCREEN,
                                0, 1, 0);
        } else {
            const int _NET_WM_STATE_REMOVE = 0;
            _wnd_x11_send_event(_wnd.x11.NET_WM_STATE,
                                _NET_WM_STATE_REMOVE,
                                _wnd.x11.NET_WM_STATE_FULLSCREEN,
                                0, 1, 0);
        }
    }
    XFlush(_wnd.x11.display);
}

_WND_PRIVATE void _wnd_x11_create_hidden_cursor(void) {
    WND_ASSERT(0 == _wnd.x11.hidden_cursor);
    static char empty[8] = {0};
    Pixmap pixmap = XCreateBitmapFromData(_wnd.x11.display, _wnd.x11.root, empty, 8, 8);
    XColor black = {0};
    _wnd.x11.hidden_cursor = XCreatePixmapCursor(_wnd.x11.display, pixmap, pixmap, &black, &black, 0, 0);
    XFreePixmap(_wnd.x11.display, pixmap);
}

_WND_PRIVATE void _wnd_x11_toggle_fullscreen(void) {
    _wnd.fullscreen = !_wnd.fullscreen;
    _wnd_x11_set_fullscreen(_wnd.fullscreen);
    _wnd_x11_update_dimensions_from_window_size();
}

_WND_PRIVATE void _wnd_x11_update_cursor(bool shown) {
    if (shown) {
        XUndefineCursor(_wnd.x11.display, _wnd.x11.window);
    } else {
        XDefineCursor(_wnd.x11.display, _wnd.x11.window, _wnd.x11.hidden_cursor);
    }
    XFlush(_wnd.x11.display);
}

_WND_PRIVATE void _wnd_x11_set_clipboard_string(const char *str) {
    WND_ASSERT(_wnd.clipboard.enabled && _wnd.clipboard.buffer);
    _wnd.clipboard.buffer[0] = 0;
    if (strlen(str) >= (size_t)_wnd.clipboard.buf_size) {
        _WND_ERROR(CLIPBOARD_STRING_TOO_BIG);
    }
    XSetSelectionOwner(_wnd.x11.display, _wnd.x11.CLIPBOARD, _wnd.x11.window, CurrentTime);
    if (XGetSelectionOwner(_wnd.x11.display, _wnd.x11.CLIPBOARD) != _wnd.x11.window) {
        _WND_ERROR(LINUX_X11_FAILED_TO_BECOME_OWNER_OF_CLIPBOARD);
    }
}

_WND_PRIVATE const char *_wnd_x11_get_clipboard_string(void) {
    WND_ASSERT(_wnd.clipboard.enabled && _wnd.clipboard.buffer);
    Atom property = XInternAtom(_wnd.x11.display, "WND_SELECTION", False);
    Atom incremental = XInternAtom(_wnd.x11.display, "INCR", False);
    const Window owner = XGetSelectionOwner(_wnd.x11.display, _wnd.x11.CLIPBOARD);
    if (owner == _wnd.x11.window) {
        return _wnd.clipboard.buffer;
    }
    // A failed conversion must never paste this client's previous selection.
    _wnd.clipboard.buffer[0] = 0;
    if (owner == None) {
        return _wnd.clipboard.buffer;
    }
    XEvent event;
    while (XCheckTypedWindowEvent(_wnd.x11.display, _wnd.x11.window, SelectionNotify, &event)) {
        // Discard replies queued after a previous paste timed out.
    }
    XConvertSelection(_wnd.x11.display,
                      _wnd.x11.CLIPBOARD,
                      _wnd.x11.UTF8_STRING,
                      property,
                      _wnd.x11.window,
                      CurrentTime);
    // A busy owner may not pump its event queue for several frames.
    if (!_wnd_x11_wait_for_event(SelectionNotify, 0.5, &event) ||
        event.xselection.selection != _wnd.x11.CLIPBOARD ||
        event.xselection.target != _wnd.x11.UTF8_STRING ||
        event.xselection.property != property) {
        return _wnd.clipboard.buffer;
    }
    char *data = NULL;
    Atom actualType;
    int actualFormat;
    unsigned long itemCount, bytesAfter;
    const int ret = XGetWindowProperty(_wnd.x11.display,
                                       event.xselection.requestor,
                                       event.xselection.property,
                                       0,
                                       LONG_MAX,
                                       True,
                                       _wnd.x11.UTF8_STRING,
                                       &actualType,
                                       &actualFormat,
                                       &itemCount,
                                       &bytesAfter,
                                       (unsigned char **)&data);
    if (ret != Success || data == NULL) {
        if (data != NULL) {
            XFree(data);
        }
        return _wnd.clipboard.buffer;
    }
    if ((actualType == incremental) || (itemCount >= (size_t)_wnd.clipboard.buf_size)) {
        _WND_ERROR(CLIPBOARD_STRING_TOO_BIG);
        XFree(data);
        return _wnd.clipboard.buffer;
    }
    if (actualType == _wnd.x11.UTF8_STRING && actualFormat == 8 && !bytesAfter) {
        _wnd_strcpy(data, _wnd.clipboard.buffer, (size_t)_wnd.clipboard.buf_size);
    }
    XFree(data);
    return _wnd.clipboard.buffer;
}

_WND_PRIVATE void _wnd_x11_update_window_title(void) {
    Xutf8SetWMProperties(_wnd.x11.display,
                         _wnd.x11.window,
                         _wnd.window_title, _wnd.window_title,
                         NULL, 0, NULL, NULL, NULL);
    XChangeProperty(_wnd.x11.display, _wnd.x11.window,
                    _wnd.x11.NET_WM_NAME, _wnd.x11.UTF8_STRING, 8,
                    PropModeReplace,
                    (unsigned char *)_wnd.window_title,
                    strlen(_wnd.window_title));
    XChangeProperty(_wnd.x11.display, _wnd.x11.window,
                    _wnd.x11.NET_WM_ICON_NAME, _wnd.x11.UTF8_STRING, 8,
                    PropModeReplace,
                    (unsigned char *)_wnd.window_title,
                    strlen(_wnd.window_title));
    XFlush(_wnd.x11.display);
}

_WND_PRIVATE void _wnd_x11_create_window(Visual *visual_or_null, int depth) {
    Visual *visual = visual_or_null;
    if (0 == visual_or_null) {
        visual = DefaultVisual(_wnd.x11.display, _wnd.x11.screen);
        depth = DefaultDepth(_wnd.x11.display, _wnd.x11.screen);
    }
    _wnd.x11.colormap = XCreateColormap(_wnd.x11.display, _wnd.x11.root, visual, AllocNone);
    _WND_STRUCT(XSetWindowAttributes, wa);
    const uint32_t wamask = CWBorderPixel | CWColormap | CWEventMask;
    wa.colormap = _wnd.x11.colormap;
    wa.border_pixel = 0;
    wa.event_mask = StructureNotifyMask | KeyPressMask | KeyReleaseMask |
                    PointerMotionMask | ButtonPressMask | ButtonReleaseMask |
                    ExposureMask | FocusChangeMask | VisibilityChangeMask |
                    EnterWindowMask | LeaveWindowMask | PropertyChangeMask;

    int display_width = DisplayWidth(_wnd.x11.display, _wnd.x11.screen);
    int display_height = DisplayHeight(_wnd.x11.display, _wnd.x11.screen);
    // NOTE: do *NOT* use _wnd.dpi_scale for the size multiplicator!
    const float window_scale = _wnd.x11.dpi / 96.0f;
    int x11_window_width = _wnd_roundf_gzero(_wnd.window_width * window_scale);
    int x11_window_height = _wnd_roundf_gzero(_wnd.window_height * window_scale);
    if (0 == _wnd.window_width) {
        x11_window_width = (display_width * 4) / 5;
    }
    if (0 == _wnd.window_height) {
        x11_window_height = (display_height * 4) / 5;
    }
    _wnd_x11_grab_error_handler();
    _wnd.x11.window = XCreateWindow(_wnd.x11.display,
                                    _wnd.x11.root,
                                    0, 0,
                                    (uint32_t)x11_window_width,
                                    (uint32_t)x11_window_height,
                                    0, /* border width */
                                    depth, /* color depth */
                                    InputOutput,
                                    visual,
                                    wamask,
                                    &wa);
    _wnd_x11_release_error_handler();
    if (!_wnd.x11.window) {
        _WND_PANIC(LINUX_X11_CREATE_WINDOW_FAILED);
    }
    Atom protocols[] = {
        _wnd.x11.WM_DELETE_WINDOW};
    XSetWMProtocols(_wnd.x11.display, _wnd.x11.window, protocols, 1);

    // NOTE: PPosition and PSize are obsolete and ignored
    XSizeHints *hints = XAllocSizeHints();
    hints->flags = PWinGravity;
    hints->win_gravity = CenterGravity;
    XSetWMNormalHints(_wnd.x11.display, _wnd.x11.window, hints);
    XFree(hints);

    _wnd_x11_update_window_title();
    _wnd_x11_update_dimensions_from_window_size();
}

_WND_PRIVATE void _wnd_x11_destroy_window(void) {
    if (_wnd.x11.window) {
        XUnmapWindow(_wnd.x11.display, _wnd.x11.window);
        XDestroyWindow(_wnd.x11.display, _wnd.x11.window);
        _wnd.x11.window = 0;
    }
    if (_wnd.x11.colormap) {
        XFreeColormap(_wnd.x11.display, _wnd.x11.colormap);
        _wnd.x11.colormap = 0;
    }
    XFlush(_wnd.x11.display);
}

_WND_PRIVATE bool _wnd_x11_window_visible(void) {
    XWindowAttributes wa;
    XGetWindowAttributes(_wnd.x11.display, _wnd.x11.window, &wa);
    return wa.map_state == IsViewable;
}

_WND_PRIVATE void _wnd_x11_show_window(void) {
    if (!_wnd_x11_window_visible()) {
        XMapWindow(_wnd.x11.display, _wnd.x11.window);
        XEvent dummy;
        _wnd_x11_wait_for_event(VisibilityNotify, 0.1, &dummy);
        XRaiseWindow(_wnd.x11.display, _wnd.x11.window);
        XFlush(_wnd.x11.display);
    }
}

_WND_PRIVATE void _wnd_x11_hide_window(void) {
    XUnmapWindow(_wnd.x11.display, _wnd.x11.window);
    XFlush(_wnd.x11.display);
}

_WND_PRIVATE unsigned long _wnd_x11_get_window_property(Window window, Atom property, Atom type, unsigned char **value) {
    Atom actualType;
    int actualFormat;
    unsigned long itemCount, bytesAfter;
    XGetWindowProperty(_wnd.x11.display,
                       window,
                       property,
                       0,
                       LONG_MAX,
                       False,
                       type,
                       &actualType,
                       &actualFormat,
                       &itemCount,
                       &bytesAfter,
                       value);
    return itemCount;
}

_WND_PRIVATE int _wnd_x11_get_window_state(void) {
    int result = WithdrawnState;

    struct {
        CARD32 state;
        Window icon;
    } *state = NULL;

    if (_wnd_x11_get_window_property(_wnd.x11.window, _wnd.x11.WM_STATE, _wnd.x11.WM_STATE, (unsigned char **)&state) >= 2) {
        result = (int)state->state;
    }
    if (state) {
        XFree(state);
    }
    return result;
}

_WND_PRIVATE bool _wnd_x11_window_focused(void) {
    return _wnd.x11.window_focused;
}

_WND_PRIVATE void _wnd_x11_lock_mouse(bool lock) {
    _wnd.x11.requested_mouse_lock = lock;
}

_WND_PRIVATE void _wnd_x11_do_lock_mouse(void) {
    int result = XGrabPointer(
        _wnd.x11.display, // display
        _wnd.x11.window, // grab_window
        True, // owner_events
        ButtonPressMask | ButtonReleaseMask | PointerMotionMask, // event_mask
        GrabModeAsync, // pointer_mode
        GrabModeAsync, // keyboard_mode
        _wnd.x11.window, // confine_to
        _wnd.x11.hidden_cursor, // cursor
        CurrentTime); // time
    if (result == GrabSuccess) {
        _wnd.mouse.locked = true;
        _wnd.mouse.dx = 0.0f;
        _wnd.mouse.dy = 0.0f;
        if (_wnd.x11.xi.available) {
            XIEventMask em;
            unsigned char mask[XIMaskLen(XI_RawMotion)] = {0}; // XIMaskLen is a macro
            em.deviceid = XIAllMasterDevices;
            em.mask_len = sizeof(mask);
            em.mask = mask;
            XISetMask(mask, XI_RawMotion);
            XISelectEvents(_wnd.x11.display, _wnd.x11.root, &em, 1);
        }
    }
}

_WND_PRIVATE void _wnd_x11_do_unlock_mouse(void) {
    if (_wnd.x11.xi.available) {
        XIEventMask em;
        unsigned char mask[] = {0};
        em.deviceid = XIAllMasterDevices;
        em.mask_len = sizeof(mask);
        em.mask = mask;
        XISelectEvents(_wnd.x11.display, _wnd.x11.root, &em, 1);
    }

    _wnd.mouse.dx = 0.0f;
    _wnd.mouse.dy = 0.0f;
    _wnd.mouse.locked = false;

    XWarpPointer(_wnd.x11.display, None, _wnd.x11.window, 0, 0, 0, 0, (int)_wnd.mouse.x, (int)_wnd.mouse.y);
    XUngrabPointer(_wnd.x11.display, CurrentTime);
}

_WND_PRIVATE void _wnd_x11_update_mouse_lock(void) {
    // mouse lock can only be active when we're the active window
    if (!_wnd_x11_window_focused()) {
        // unlock mouse if currently locked
        if (_wnd.mouse.locked) {
            _wnd_x11_do_unlock_mouse();
        }
        return;
    }

    // nothing to do if requested lock state matches current lock state
    const bool lock = _wnd.x11.requested_mouse_lock;
    if (lock == _wnd.mouse.locked) {
        return;
    }

    // otherwise change into desired state
    if (lock) {
        _wnd_x11_do_lock_mouse();
    } else {
        _wnd_x11_do_unlock_mouse();
    }
    // XFlush will be called right after this function
}

_WND_PRIVATE uint32_t _wnd_x11_key_modifier_bit(wnd_keycode key) {
    switch (key) {
    case WND_KEYCODE_LEFT_SHIFT:
    case WND_KEYCODE_RIGHT_SHIFT:
        return WND_MODIFIER_SHIFT;
    case WND_KEYCODE_LEFT_CONTROL:
    case WND_KEYCODE_RIGHT_CONTROL:
        return WND_MODIFIER_CTRL;
    case WND_KEYCODE_LEFT_ALT:
    case WND_KEYCODE_RIGHT_ALT:
        return WND_MODIFIER_ALT;
    case WND_KEYCODE_LEFT_SUPER:
    case WND_KEYCODE_RIGHT_SUPER:
        return WND_MODIFIER_SUPER;
    default:
        return 0;
    }
}

_WND_PRIVATE uint32_t _wnd_x11_button_modifier_bit(wnd_mousebutton btn) {
    switch (btn) {
    case WND_MOUSEBUTTON_LEFT:
        return WND_MODIFIER_LMB;
    case WND_MOUSEBUTTON_RIGHT:
        return WND_MODIFIER_RMB;
    case WND_MOUSEBUTTON_MIDDLE:
        return WND_MODIFIER_MMB;
    default:
        return 0;
    }
}

_WND_PRIVATE uint32_t _wnd_x11_mods(uint32_t x11_mods) {
    uint32_t mods = 0;
    if (x11_mods & ShiftMask) {
        mods |= WND_MODIFIER_SHIFT;
    }
    if (x11_mods & ControlMask) {
        mods |= WND_MODIFIER_CTRL;
    }
    if (x11_mods & Mod1Mask) {
        mods |= WND_MODIFIER_ALT;
    }
    if (x11_mods & Mod4Mask) {
        mods |= WND_MODIFIER_SUPER;
    }
    if (x11_mods & Button1Mask) {
        mods |= WND_MODIFIER_LMB;
    }
    if (x11_mods & Button2Mask) {
        mods |= WND_MODIFIER_MMB;
    }
    if (x11_mods & Button3Mask) {
        mods |= WND_MODIFIER_RMB;
    }
    return mods;
}

_WND_PRIVATE wnd_mousebutton _wnd_x11_translate_button(const XEvent *event) {
    switch (event->xbutton.button) {
    case Button1:
        return WND_MOUSEBUTTON_LEFT;
    case Button2:
        return WND_MOUSEBUTTON_MIDDLE;
    case Button3:
        return WND_MOUSEBUTTON_RIGHT;
    default:
        return WND_MOUSEBUTTON_INVALID;
    }
}

_WND_PRIVATE void _wnd_x11_mouse_update(int x, int y, bool clear_dxdy) {
    if (!_wnd.mouse.locked) {
        const float new_x = (float)x;
        const float new_y = (float)y;
        if (clear_dxdy) {
            _wnd.mouse.dx = 0.0f;
            _wnd.mouse.dy = 0.0f;
        } else if (_wnd.mouse.pos_valid) {
            _wnd.mouse.dx = new_x - _wnd.mouse.x;
            _wnd.mouse.dy = new_y - _wnd.mouse.y;
        }
        _wnd.mouse.x = new_x;
        _wnd.mouse.y = new_y;
        _wnd.mouse.pos_valid = true;
    }
}

_WND_PRIVATE void _wnd_x11_mouse_event(wnd_event_type type, wnd_mousebutton btn, uint32_t mods, Time time) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd.event.time_ns = (int64_t)time * 1000000;
        _wnd.event.mouse_button = btn;
        _wnd.event.modifiers = mods;
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE void _wnd_x11_scroll_event(float x, float y, uint32_t mods) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(WND_EVENTTYPE_MOUSE_SCROLL);
        _wnd.event.modifiers = mods;
        _wnd.event.scroll_x = x;
        _wnd.event.scroll_y = y;
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE void _wnd_x11_key_event(wnd_event_type type, wnd_keycode key, bool repeat, uint32_t mods) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(type);
        _wnd.event.key_code = key;
        _wnd.event.key_repeat = repeat;
        _wnd.event.modifiers = mods;
        _wnd_call_event(&_wnd.event);
        /* check if a CLIPBOARD_PASTED event must be sent too */
        if (_wnd.clipboard.enabled &&
            (type == WND_EVENTTYPE_KEY_DOWN) &&
            (_wnd.event.modifiers == WND_MODIFIER_CTRL) &&
            (_wnd.event.key_code == WND_KEYCODE_V)) {
            _wnd_init_event(WND_EVENTTYPE_CLIPBOARD_PASTED);
            _wnd_call_event(&_wnd.event);
        }
    }
}

_WND_PRIVATE void _wnd_x11_char_event(uint32_t chr, bool repeat, uint32_t mods) {
    if (_wnd_events_enabled()) {
        _wnd_init_event(WND_EVENTTYPE_CHAR);
        _wnd.event.char_code = chr;
        _wnd.event.key_repeat = repeat;
        _wnd.event.modifiers = mods;
        _wnd_call_event(&_wnd.event);
    }
}

_WND_PRIVATE wnd_keycode _wnd_x11_translate_key(int scancode) {
    if ((scancode >= 0) && (scancode < _WND_X11_MAX_X11_KEYCODES)) {
        return _wnd.keycodes[scancode];
    } else {
        return WND_KEYCODE_INVALID;
    }
}

_WND_PRIVATE int32_t _wnd_x11_keysym_to_unicode(KeySym keysym) {
    int min = 0;
    int max = sizeof(_wnd_x11_keysymtab) / sizeof(struct _wnd_x11_codepair) - 1;
    int mid;

    /* First check for Latin-1 characters (1:1 mapping) */
    if ((keysym >= 0x0020 && keysym <= 0x007e) ||
        (keysym >= 0x00a0 && keysym <= 0x00ff)) {
        return keysym;
    }

    /* Also check for directly encoded 24-bit UCS characters */
    if ((keysym & 0xff000000) == 0x01000000) {
        return keysym & 0x00ffffff;
    }

    /* Binary search in table */
    while (max >= min) {
        mid = (min + max) / 2;
        if (_wnd_x11_keysymtab[mid].keysym < keysym) {
            min = mid + 1;
        } else if (_wnd_x11_keysymtab[mid].keysym > keysym) {
            max = mid - 1;
        } else {
            return _wnd_x11_keysymtab[mid].ucs;
        }
    }

    /* No matching Unicode value found */
    return -1;
}

_WND_PRIVATE bool _wnd_x11_keypress_repeat(int keycode) {
    bool repeat = false;
    if ((keycode >= 0) && (keycode < _WND_X11_MAX_X11_KEYCODES)) {
        repeat = _wnd.x11.key_repeat[keycode];
        _wnd.x11.key_repeat[keycode] = true;
    }
    return repeat;
}

_WND_PRIVATE void _wnd_x11_keyrelease_repeat(int keycode) {
    if ((keycode >= 0) && (keycode < _WND_X11_MAX_X11_KEYCODES)) {
        _wnd.x11.key_repeat[keycode] = false;
    }
}

_WND_PRIVATE void _wnd_x11_on_genericevent(XEvent *event) {
    if (_wnd.mouse.locked && _wnd.x11.xi.available) {
        if (event->xcookie.extension == _wnd.x11.xi.major_opcode) {
            if (XGetEventData(_wnd.x11.display, &event->xcookie)) {
                if (event->xcookie.evtype == XI_RawMotion) {
                    XIRawEvent *re = (XIRawEvent *)event->xcookie.data;
                    if (re->valuators.mask_len) {
                        const double *values = re->raw_values;
                        if (XIMaskIsSet(re->valuators.mask, 0)) {
                            _wnd.mouse.dx = (float)*values;
                            values++;
                        }
                        if (XIMaskIsSet(re->valuators.mask, 1)) {
                            _wnd.mouse.dy = (float)*values;
                        }
                        _wnd_x11_mouse_event(WND_EVENTTYPE_MOUSE_MOVE, WND_MOUSEBUTTON_INVALID, _wnd_x11_mods(event->xmotion.state), event->xmotion.time);
                    }
                }
                XFreeEventData(_wnd.x11.display, &event->xcookie);
            }
        }
    }
}

_WND_PRIVATE void _wnd_x11_on_focusin(XEvent *event) {
    // NOTE: ignoring NotifyGrab and NotifyUngrab is same behaviour as GLFW
    if ((event->xfocus.mode != NotifyGrab) && (event->xfocus.mode != NotifyUngrab)) {
        _wnd.x11.window_focused = true;
        _wnd_x11_app_event(WND_EVENTTYPE_FOCUSED);
    }
}

_WND_PRIVATE void _wnd_x11_on_focusout(XEvent *event) {
    // NOTE: ignoring NotifyGrab and NotifyUngrab is same behaviour as GLFW
    if ((event->xfocus.mode != NotifyGrab) && (event->xfocus.mode != NotifyUngrab)) {
        _wnd.x11.window_focused = false;
        _wnd_x11_app_event(WND_EVENTTYPE_UNFOCUSED);
    }
}

_WND_PRIVATE void _wnd_x11_on_keypress(XEvent *event) {
    int keycode = (int)event->xkey.keycode;

    const wnd_keycode key = _wnd_x11_translate_key(keycode);
    const bool repeat = _wnd_x11_keypress_repeat(keycode);
    uint32_t mods = _wnd_x11_mods(event->xkey.state);
    // X11 doesn't set modifier bit on key down, so emulate that
    mods |= _wnd_x11_key_modifier_bit(key);
    if (key != WND_KEYCODE_INVALID) {
        _wnd_x11_key_event(WND_EVENTTYPE_KEY_DOWN, key, repeat, mods);
    }
    KeySym keysym;
    XLookupString(&event->xkey, NULL, 0, &keysym, NULL);
    int32_t chr = _wnd_x11_keysym_to_unicode(keysym);
    if (chr > 0) {
        _wnd_x11_char_event((uint32_t)chr, repeat, mods);
    }
}

_WND_PRIVATE void _wnd_x11_on_keyrelease(XEvent *event) {
    int keycode = (int)event->xkey.keycode;
    const wnd_keycode key = _wnd_x11_translate_key(keycode);
    _wnd_x11_keyrelease_repeat(keycode);
    if (key != WND_KEYCODE_INVALID) {
        uint32_t mods = _wnd_x11_mods(event->xkey.state);
        // X11 doesn't clear modifier bit on key up, so emulate that
        mods &= ~_wnd_x11_key_modifier_bit(key);
        _wnd_x11_key_event(WND_EVENTTYPE_KEY_UP, key, false, mods);
    }
}

_WND_PRIVATE void _wnd_x11_on_buttonpress(XEvent *event) {
    _wnd_x11_mouse_update(event->xbutton.x, event->xbutton.y, false);
    const wnd_mousebutton btn = _wnd_x11_translate_button(event);
    uint32_t mods = _wnd_x11_mods(event->xbutton.state);
    // X11 doesn't set modifier bit on button down, so emulate that
    mods |= _wnd_x11_button_modifier_bit(btn);
    if (btn != WND_MOUSEBUTTON_INVALID) {
        _wnd_x11_mouse_event(WND_EVENTTYPE_MOUSE_DOWN, btn, mods, event->xbutton.time);
        _wnd.x11.mouse_buttons |= (1 << btn);
    } else {
        // might be a scroll event
        switch (event->xbutton.button) {
        case 4:
            _wnd_x11_scroll_event(0.0f, 1.0f, mods);
            break;
        case 5:
            _wnd_x11_scroll_event(0.0f, -1.0f, mods);
            break;
        case 6:
            _wnd_x11_scroll_event(1.0f, 0.0f, mods);
            break;
        case 7:
            _wnd_x11_scroll_event(-1.0f, 0.0f, mods);
            break;
        }
    }
}

_WND_PRIVATE void _wnd_x11_on_buttonrelease(XEvent *event) {
    _wnd_x11_mouse_update(event->xbutton.x, event->xbutton.y, false);
    const wnd_mousebutton btn = _wnd_x11_translate_button(event);
    if (btn != WND_MOUSEBUTTON_INVALID) {
        uint32_t mods = _wnd_x11_mods(event->xbutton.state);
        // X11 doesn't clear modifier bit on button up, so emulate that
        mods &= ~_wnd_x11_button_modifier_bit(btn);
        _wnd_x11_mouse_event(WND_EVENTTYPE_MOUSE_UP, btn, mods, event->xbutton.time);
        _wnd.x11.mouse_buttons &= ~(1 << btn);
    }
}

_WND_PRIVATE void _wnd_x11_on_enternotify(XEvent *event) {
    // don't send enter/leave events while mouse button held down
    if (0 == _wnd.x11.mouse_buttons) {
        _wnd_x11_mouse_update(event->xcrossing.x, event->xcrossing.y, true);
        _wnd_x11_mouse_event(WND_EVENTTYPE_MOUSE_ENTER, WND_MOUSEBUTTON_INVALID, _wnd_x11_mods(event->xcrossing.state), event->xcrossing.time);
    }
}

_WND_PRIVATE void _wnd_x11_on_leavenotify(XEvent *event) {
    if (0 == _wnd.x11.mouse_buttons) {
        _wnd_x11_mouse_update(event->xcrossing.x, event->xcrossing.y, true);
        _wnd_x11_mouse_event(WND_EVENTTYPE_MOUSE_LEAVE, WND_MOUSEBUTTON_INVALID, _wnd_x11_mods(event->xcrossing.state), event->xcrossing.time);
    }
}

_WND_PRIVATE void _wnd_x11_on_motionnotify(XEvent *event) {
    if (!_wnd.mouse.locked) {
        _wnd_x11_mouse_update(event->xmotion.x, event->xmotion.y, false);
        _wnd_x11_mouse_event(WND_EVENTTYPE_MOUSE_MOVE, WND_MOUSEBUTTON_INVALID, _wnd_x11_mods(event->xmotion.state), event->xmotion.time);
    }
}

_WND_PRIVATE void _wnd_x11_on_propertynotify(XEvent *event) {
    if (event->xproperty.state == PropertyNewValue) {
        if (event->xproperty.atom == _wnd.x11.WM_STATE) {
            const int state = _wnd_x11_get_window_state();
            if (state != _wnd.x11.window_state) {
                _wnd.x11.window_state = state;
                if (state == IconicState) {
                    _wnd_x11_app_event(WND_EVENTTYPE_ICONIFIED);
                } else if (state == NormalState) {
                    _wnd_x11_app_event(WND_EVENTTYPE_RESTORED);
                }
            }
        }
    }
}

_WND_PRIVATE void _wnd_x11_on_clientmessage(XEvent *event) {
    if (XFilterEvent(event, None)) {
        return;
    }
    if (event->xclient.message_type == _wnd.x11.WM_PROTOCOLS) {
        const Atom protocol = (Atom)event->xclient.data.l[0];
        if (protocol == _wnd.x11.WM_DELETE_WINDOW) {
            _wnd.quit_requested = true;
        }
    }
}

_WND_PRIVATE void _wnd_x11_on_selectionrequest(XEvent *event) {
    XSelectionRequestEvent *req = &event->xselectionrequest;
    if (req->selection != _wnd.x11.CLIPBOARD) {
        return;
    }
    if (!_wnd.clipboard.enabled) {
        return;
    }
    WND_ASSERT(_wnd.clipboard.buffer);
    _WND_STRUCT(XSelectionEvent, reply);
    reply.type = SelectionNotify;
    reply.display = req->display;
    reply.requestor = req->requestor;
    reply.selection = req->selection;
    reply.target = req->target;
    reply.property = req->property;
    reply.time = req->time;
    if (req->target == _wnd.x11.UTF8_STRING) {
        XChangeProperty(_wnd.x11.display,
                        req->requestor,
                        req->property,
                        _wnd.x11.UTF8_STRING,
                        8,
                        PropModeReplace,
                        (unsigned char *)_wnd.clipboard.buffer,
                        strlen(_wnd.clipboard.buffer));
    } else if (req->target == _wnd.x11.TARGETS) {
        XChangeProperty(_wnd.x11.display,
                        req->requestor,
                        req->property,
                        XA_ATOM,
                        32,
                        PropModeReplace,
                        (unsigned char *)&_wnd.x11.UTF8_STRING,
                        1);
    } else {
        reply.property = None;
    }
    XSendEvent(_wnd.x11.display, req->requestor, False, 0, (XEvent *)&reply);
    XFlush(_wnd.x11.display);
}

_WND_PRIVATE void _wnd_x11_process_event(XEvent *event) {
    switch (event->type) {
    case GenericEvent:
        _wnd_x11_on_genericevent(event);
        break;
    case FocusIn:
        _wnd_x11_on_focusin(event);
        break;
    case FocusOut:
        _wnd_x11_on_focusout(event);
        break;
    case KeyPress:
        _wnd_x11_on_keypress(event);
        break;
    case KeyRelease:
        _wnd_x11_on_keyrelease(event);
        break;
    case ButtonPress:
        _wnd_x11_on_buttonpress(event);
        break;
    case ButtonRelease:
        _wnd_x11_on_buttonrelease(event);
        break;
    case EnterNotify:
        _wnd_x11_on_enternotify(event);
        break;
    case LeaveNotify:
        _wnd_x11_on_leavenotify(event);
        break;
    case MotionNotify:
        _wnd_x11_on_motionnotify(event);
        break;
    case PropertyNotify:
        _wnd_x11_on_propertynotify(event);
        break;
    case SelectionRequest:
        _wnd_x11_on_selectionrequest(event);
        break;
    case DestroyNotify:
        // not a bug
        break;
    case ClientMessage:
        _wnd_x11_on_clientmessage(event);
        break;
    }
}

_WND_PRIVATE void _wnd_linux_frame(void) {
    _wnd_x11_update_dimensions_from_window_size();
    _wnd_frame();
}

_WND_PRIVATE void _wnd_linux_run(const wnd_desc *desc) {
    _wnd_init_state(desc);
    _wnd.x11.window_state = NormalState;

    XInitThreads();
    XrmInitialize();
    _wnd.x11.display = XOpenDisplay(NULL);
    if (!_wnd.x11.display) {
        _WND_PANIC(LINUX_X11_OPEN_DISPLAY_FAILED);
    }
    _wnd.x11.screen = DefaultScreen(_wnd.x11.display);
    _wnd.x11.root = DefaultRootWindow(_wnd.x11.display);
    _wnd_x11_query_system_dpi();
    // (on X11 a window pixel is a framebuffer pixel)
    _wnd.dpi_scale = _wnd.x11.dpi / 96.0f;
    _wnd_x11_init_extensions();
    _wnd_x11_create_hidden_cursor();
    XkbSetDetectableAutoRepeat(_wnd.x11.display, true, NULL);
    _wnd_x11_init_keytable();
    _wnd_x11_create_window(0, 0);
    _wnd.valid = true;
    _wnd_x11_show_window();
    if (_wnd.fullscreen) {
        _wnd_x11_set_fullscreen(true);
    }

    XFlush(_wnd.x11.display);
    while (!_wnd.quit_ordered) {
        _wnd_timing_update(&_wnd.timing, 0.0);
        int count = XPending(_wnd.x11.display);
        while (count--) {
            XEvent event;
            XNextEvent(_wnd.x11.display, &event);
            _wnd_x11_process_event(&event);
        }
        _wnd_linux_frame();
        _wnd_x11_update_mouse_lock();
        XFlush(_wnd.x11.display);
        // the window closed: the program may still say no (a QUIT_REQUESTED
        // handler that clears quit_requested)
        if (_wnd.quit_requested && !_wnd.quit_ordered) {
            _wnd_x11_app_event(WND_EVENTTYPE_QUIT_REQUESTED);
            if (_wnd.quit_requested) {
                _wnd.quit_ordered = true;
            }
        }
    }
    _wnd_call_cleanup();
    _wnd_x11_destroy_window();
    if (_wnd.x11.hidden_cursor) {
        XFreeCursor(_wnd.x11.display, _wnd.x11.hidden_cursor);
    }
    XCloseDisplay(_wnd.x11.display);
    _wnd_discard_state();
}
