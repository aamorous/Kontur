/* Per-context Windows desktop GL entry points. opengl32.dll exports only
 * GL 1.1; WGL resolves newer core and extension functions after make-current.
 * Include after the matching GL headers, before any executor GL call sites. */
#ifndef KENGINE_WINDOWS_GL_H
#define KENGINE_WINDOWS_GL_H
#define KG_WINDOWS_GL_COMMON(X)                                  \
    X(PFNGLACTIVETEXTUREPROC, ActiveTexture)                     \
    X(PFNGLATTACHSHADERPROC, AttachShader)                       \
    X(PFNGLBINDBUFFERPROC, BindBuffer)                           \
    X(PFNGLBLENDFUNCSEPARATEPROC, BlendFuncSeparate)             \
    X(PFNGLBUFFERDATAPROC, BufferData)                           \
    X(PFNGLBUFFERSUBDATAPROC, BufferSubData)                     \
    X(PFNGLCOMPILESHADERPROC, CompileShader)                     \
    X(PFNGLCOMPRESSEDTEXIMAGE2DPROC, CompressedTexImage2D)       \
    X(PFNGLCREATEPROGRAMPROC, CreateProgram)                     \
    X(PFNGLCREATESHADERPROC, CreateShader)                       \
    X(PFNGLDELETEBUFFERSPROC, DeleteBuffers)                     \
    X(PFNGLDELETEPROGRAMPROC, DeleteProgram)                     \
    X(PFNGLDELETESHADERPROC, DeleteShader)                       \
    X(PFNGLENABLEVERTEXATTRIBARRAYPROC, EnableVertexAttribArray) \
    X(PFNGLGENBUFFERSPROC, GenBuffers)                           \
    X(PFNGLGETPROGRAMINFOLOGPROC, GetProgramInfoLog)             \
    X(PFNGLGETPROGRAMIVPROC, GetProgramiv)                       \
    X(PFNGLGETSHADERINFOLOGPROC, GetShaderInfoLog)               \
    X(PFNGLGETSHADERIVPROC, GetShaderiv)                         \
    X(PFNGLGETUNIFORMLOCATIONPROC, GetUniformLocation)           \
    X(PFNGLLINKPROGRAMPROC, LinkProgram)                         \
    X(PFNGLSHADERSOURCEPROC, ShaderSource)                       \
    X(PFNGLUNIFORM1IPROC, Uniform1i)                             \
    X(PFNGLUSEPROGRAMPROC, UseProgram)                           \
    X(PFNGLVERTEXATTRIBPOINTERPROC, VertexAttribPointer)
#if defined(KG_WINDOWS_GL_LEGACY)
#define KG_WINDOWS_GL_EXTRA(X)                                         \
    X(PFNGLBINDATTRIBLOCATIONPROC, BindAttribLocation)                 \
    X(PFNGLBINDFRAMEBUFFEREXTPROC, BindFramebufferEXT)                 \
    X(PFNGLBINDRENDERBUFFEREXTPROC, BindRenderbufferEXT)               \
    X(PFNGLBLENDEQUATIONPROC, BlendEquation)                           \
    X(PFNGLCHECKFRAMEBUFFERSTATUSEXTPROC, CheckFramebufferStatusEXT)   \
    X(PFNGLDELETEFRAMEBUFFERSEXTPROC, DeleteFramebuffersEXT)           \
    X(PFNGLDELETERENDERBUFFERSEXTPROC, DeleteRenderbuffersEXT)         \
    X(PFNGLDISABLEVERTEXATTRIBARRAYPROC, DisableVertexAttribArray)     \
    X(PFNGLFRAMEBUFFERRENDERBUFFEREXTPROC, FramebufferRenderbufferEXT) \
    X(PFNGLFRAMEBUFFERTEXTURE2DEXTPROC, FramebufferTexture2DEXT)       \
    X(PFNGLGENFRAMEBUFFERSEXTPROC, GenFramebuffersEXT)                 \
    X(PFNGLGENRENDERBUFFERSEXTPROC, GenRenderbuffersEXT)               \
    X(PFNGLGENERATEMIPMAPEXTPROC, GenerateMipmapEXT)                   \
    X(PFNGLGETACTIVEUNIFORMPROC, GetActiveUniform)                     \
    X(PFNGLRENDERBUFFERSTORAGEEXTPROC, RenderbufferStorageEXT)         \
    X(PFNGLUNIFORM1FVPROC, Uniform1fv)                                 \
    X(PFNGLUNIFORM2FVPROC, Uniform2fv)                                 \
    X(PFNGLUNIFORM3FVPROC, Uniform3fv)                                 \
    X(PFNGLUNIFORM4FVPROC, Uniform4fv)                                 \
    X(PFNGLUNIFORM4IVPROC, Uniform4iv)                                 \
    X(PFNGLUNIFORMMATRIX2FVPROC, UniformMatrix2fv)                     \
    X(PFNGLUNIFORMMATRIX3FVPROC, UniformMatrix3fv)                     \
    X(PFNGLUNIFORMMATRIX4FVPROC, UniformMatrix4fv)
#else
#define KG_WINDOWS_GL_EXTRA(X)                                   \
    X(PFNGLBINDBUFFERRANGEPROC, BindBufferRange)                 \
    X(PFNGLBINDFRAMEBUFFERPROC, BindFramebuffer)                 \
    X(PFNGLBINDSAMPLERPROC, BindSampler)                         \
    X(PFNGLBINDVERTEXARRAYPROC, BindVertexArray)                 \
    X(PFNGLBLENDEQUATIONSEPARATEPROC, BlendEquationSeparate)     \
    X(PFNGLCHECKFRAMEBUFFERSTATUSPROC, CheckFramebufferStatus)   \
    X(PFNGLCLIENTWAITSYNCPROC, ClientWaitSync)                   \
    X(PFNGLDELETEFRAMEBUFFERSPROC, DeleteFramebuffers)           \
    X(PFNGLDELETEQUERIESPROC, DeleteQueries)                     \
    X(PFNGLDELETESAMPLERSPROC, DeleteSamplers)                   \
    X(PFNGLDELETESYNCPROC, DeleteSync)                           \
    X(PFNGLDELETEVERTEXARRAYSPROC, DeleteVertexArrays)           \
    X(PFNGLDRAWARRAYSINSTANCEDPROC, DrawArraysInstanced)         \
    X(PFNGLDRAWELEMENTSINSTANCEDPROC, DrawElementsInstanced)     \
    X(PFNGLFENCESYNCPROC, FenceSync)                             \
    X(PFNGLFRAMEBUFFERTEXTURE2DPROC, FramebufferTexture2D)       \
    X(PFNGLGENFRAMEBUFFERSPROC, GenFramebuffers)                 \
    X(PFNGLGENQUERIESPROC, GenQueries)                           \
    X(PFNGLGENSAMPLERSPROC, GenSamplers)                         \
    X(PFNGLGENVERTEXARRAYSPROC, GenVertexArrays)                 \
    X(PFNGLGENERATEMIPMAPPROC, GenerateMipmap)                   \
    X(PFNGLGETACTIVEUNIFORMBLOCKIVPROC, GetActiveUniformBlockiv) \
    X(PFNGLGETQUERYOBJECTUI64VPROC, GetQueryObjectui64v)         \
    X(PFNGLGETQUERYOBJECTUIVPROC, GetQueryObjectuiv)             \
    X(PFNGLGETQUERYIVPROC, GetQueryiv)                           \
    X(PFNGLGETSTRINGIPROC, GetStringi)                           \
    X(PFNGLGETUNIFORMBLOCKINDEXPROC, GetUniformBlockIndex)       \
    X(PFNGLQUERYCOUNTERPROC, QueryCounter)                       \
    X(PFNGLSAMPLERPARAMETERIPROC, SamplerParameteri)             \
    X(PFNGLUNIFORMBLOCKBINDINGPROC, UniformBlockBinding)         \
    X(PFNGLVERTEXATTRIBDIVISORPROC, VertexAttribDivisor)         \
    X(PFNGLVERTEXATTRIBIPOINTERPROC, VertexAttribIPointer)
#endif
#define KG_WINDOWS_GL_DECLARE(type, name) static type kg_windows_gl_##name;
KG_WINDOWS_GL_COMMON(KG_WINDOWS_GL_DECLARE)
KG_WINDOWS_GL_EXTRA(KG_WINDOWS_GL_DECLARE)
#if !defined(KG_WINDOWS_GL_LEGACY)
KG_WINDOWS_GL_DECLARE(PFNGLGETPROGRAMBINARYPROC, GetProgramBinary)
KG_WINDOWS_GL_DECLARE(PFNGLPROGRAMBINARYPROC, ProgramBinary)
KG_WINDOWS_GL_DECLARE(PFNGLPROGRAMPARAMETERIPROC, ProgramParameteri)
#endif
#undef KG_WINDOWS_GL_DECLARE
#define glActiveTexture kg_windows_gl_ActiveTexture
#define glAttachShader kg_windows_gl_AttachShader
#define glBindBuffer kg_windows_gl_BindBuffer
#define glBlendFuncSeparate kg_windows_gl_BlendFuncSeparate
#define glBufferData kg_windows_gl_BufferData
#define glBufferSubData kg_windows_gl_BufferSubData
#define glCompileShader kg_windows_gl_CompileShader
#define glCompressedTexImage2D kg_windows_gl_CompressedTexImage2D
#define glCreateProgram kg_windows_gl_CreateProgram
#define glCreateShader kg_windows_gl_CreateShader
#define glDeleteBuffers kg_windows_gl_DeleteBuffers
#define glDeleteProgram kg_windows_gl_DeleteProgram
#define glDeleteShader kg_windows_gl_DeleteShader
#define glEnableVertexAttribArray kg_windows_gl_EnableVertexAttribArray
#define glGenBuffers kg_windows_gl_GenBuffers
#define glGetProgramInfoLog kg_windows_gl_GetProgramInfoLog
#define glGetProgramiv kg_windows_gl_GetProgramiv
#define glGetShaderInfoLog kg_windows_gl_GetShaderInfoLog
#define glGetShaderiv kg_windows_gl_GetShaderiv
#define glGetUniformLocation kg_windows_gl_GetUniformLocation
#define glLinkProgram kg_windows_gl_LinkProgram
#define glShaderSource kg_windows_gl_ShaderSource
#define glUniform1i kg_windows_gl_Uniform1i
#define glUseProgram kg_windows_gl_UseProgram
#define glVertexAttribPointer kg_windows_gl_VertexAttribPointer
#if defined(KG_WINDOWS_GL_LEGACY)
#define glBindAttribLocation kg_windows_gl_BindAttribLocation
#define glBindFramebufferEXT kg_windows_gl_BindFramebufferEXT
#define glBindRenderbufferEXT kg_windows_gl_BindRenderbufferEXT
#define glBlendEquation kg_windows_gl_BlendEquation
#define glCheckFramebufferStatusEXT kg_windows_gl_CheckFramebufferStatusEXT
#define glDeleteFramebuffersEXT kg_windows_gl_DeleteFramebuffersEXT
#define glDeleteRenderbuffersEXT kg_windows_gl_DeleteRenderbuffersEXT
#define glDisableVertexAttribArray kg_windows_gl_DisableVertexAttribArray
#define glFramebufferRenderbufferEXT kg_windows_gl_FramebufferRenderbufferEXT
#define glFramebufferTexture2DEXT kg_windows_gl_FramebufferTexture2DEXT
#define glGenFramebuffersEXT kg_windows_gl_GenFramebuffersEXT
#define glGenRenderbuffersEXT kg_windows_gl_GenRenderbuffersEXT
#define glGenerateMipmapEXT kg_windows_gl_GenerateMipmapEXT
#define glGetActiveUniform kg_windows_gl_GetActiveUniform
#define glRenderbufferStorageEXT kg_windows_gl_RenderbufferStorageEXT
#define glUniform1fv kg_windows_gl_Uniform1fv
#define glUniform2fv kg_windows_gl_Uniform2fv
#define glUniform3fv kg_windows_gl_Uniform3fv
#define glUniform4fv kg_windows_gl_Uniform4fv
#define glUniform4iv kg_windows_gl_Uniform4iv
#define glUniformMatrix2fv kg_windows_gl_UniformMatrix2fv
#define glUniformMatrix3fv kg_windows_gl_UniformMatrix3fv
#define glUniformMatrix4fv kg_windows_gl_UniformMatrix4fv
#else
#define glBindBufferRange kg_windows_gl_BindBufferRange
#define glBindFramebuffer kg_windows_gl_BindFramebuffer
#define glBindSampler kg_windows_gl_BindSampler
#define glBindVertexArray kg_windows_gl_BindVertexArray
#define glBlendEquationSeparate kg_windows_gl_BlendEquationSeparate
#define glCheckFramebufferStatus kg_windows_gl_CheckFramebufferStatus
#define glClientWaitSync kg_windows_gl_ClientWaitSync
#define glDeleteFramebuffers kg_windows_gl_DeleteFramebuffers
#define glDeleteQueries kg_windows_gl_DeleteQueries
#define glDeleteSamplers kg_windows_gl_DeleteSamplers
#define glDeleteSync kg_windows_gl_DeleteSync
#define glDeleteVertexArrays kg_windows_gl_DeleteVertexArrays
#define glDrawArraysInstanced kg_windows_gl_DrawArraysInstanced
#define glDrawElementsInstanced kg_windows_gl_DrawElementsInstanced
#define glFenceSync kg_windows_gl_FenceSync
#define glFramebufferTexture2D kg_windows_gl_FramebufferTexture2D
#define glGenFramebuffers kg_windows_gl_GenFramebuffers
#define glGenQueries kg_windows_gl_GenQueries
#define glGenSamplers kg_windows_gl_GenSamplers
#define glGenVertexArrays kg_windows_gl_GenVertexArrays
#define glGenerateMipmap kg_windows_gl_GenerateMipmap
#define glGetActiveUniformBlockiv kg_windows_gl_GetActiveUniformBlockiv
#define glGetProgramBinary kg_windows_gl_GetProgramBinary
#define glGetQueryObjectui64v kg_windows_gl_GetQueryObjectui64v
#define glGetQueryObjectuiv kg_windows_gl_GetQueryObjectuiv
#define glGetQueryiv kg_windows_gl_GetQueryiv
#define glGetStringi kg_windows_gl_GetStringi
#define glGetUniformBlockIndex kg_windows_gl_GetUniformBlockIndex
#define glProgramBinary kg_windows_gl_ProgramBinary
#define glProgramParameteri kg_windows_gl_ProgramParameteri
#define glQueryCounter kg_windows_gl_QueryCounter
#define glSamplerParameteri kg_windows_gl_SamplerParameteri
#define glUniformBlockBinding kg_windows_gl_UniformBlockBinding
#define glVertexAttribDivisor kg_windows_gl_VertexAttribDivisor
#define glVertexAttribIPointer kg_windows_gl_VertexAttribIPointer
#endif
static const char *kg_windows_gl_load(kg_proc_loader loader) {
    if (!loader)
        return "Windows GL procedure loader is required";
#define KG_WINDOWS_GL_LOAD(type, name)               \
    kg_windows_gl_##name = (type)loader("gl" #name); \
    if (!kg_windows_gl_##name)                       \
        return "Windows GL procedure unavailable: gl" #name;
    KG_WINDOWS_GL_COMMON(KG_WINDOWS_GL_LOAD)
    KG_WINDOWS_GL_EXTRA(KG_WINDOWS_GL_LOAD)
#undef KG_WINDOWS_GL_LOAD
#if !defined(KG_WINDOWS_GL_LEGACY)
    kg_windows_gl_GetProgramBinary = (PFNGLGETPROGRAMBINARYPROC)loader("glGetProgramBinary");
    kg_windows_gl_ProgramBinary = (PFNGLPROGRAMBINARYPROC)loader("glProgramBinary");
    kg_windows_gl_ProgramParameteri = (PFNGLPROGRAMPARAMETERIPROC)loader("glProgramParameteri");
#endif
    return NULL;
}

#undef KG_WINDOWS_GL_COMMON
#undef KG_WINDOWS_GL_EXTRA
#endif
