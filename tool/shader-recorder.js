// Runs in the page before the app and notes every shader program the first time it is drawn with:
// sources, vertex layout and blend mode. Only a development tool (tool/shader-seed.mjs); the app
// itself never carries it. Result: `window.shaderPrograms`.
(() => {
  'use strict';
  const bindings = new WeakMap(), current = new WeakMap(), drawn = new WeakSet(), instancing = new WeakSet();
  const programs = window.shaderPrograms = [];
  const note = (gl, [mode]) => {
    const program = current.get(gl);
    if (!program || drawn.has(program)) return;
    drawn.add(program);
    // `gl`: the WebGL version. Version 1 knows no integer inputs, and divisors only with the extension:
    // asking for them regardless would leave an error behind that the app finds.
    const version = window.WebGL2RenderingContext && gl instanceof WebGL2RenderingContext ? 2 : 1, divisors = version === 2 || instancing.has(gl);
    const entry = { gl: version, a: [], m: mode, t: Math.round(performance.now()) };
    for (const shader of gl.getAttachedShaders(program)) { const source = gl.getShaderSource(shader); entry[source.includes('gl_Position') ? 'v' : 'f'] = source; }
    for (const [location, name] of bindings.get(program) ?? []) {
      const get = key => gl.getVertexAttrib(location, key);
      entry.a.push([location, name, get(gl.VERTEX_ATTRIB_ARRAY_SIZE), get(gl.VERTEX_ATTRIB_ARRAY_TYPE), +get(gl.VERTEX_ATTRIB_ARRAY_NORMALIZED), get(gl.VERTEX_ATTRIB_ARRAY_STRIDE), gl.getVertexAttribOffset(location, gl.VERTEX_ATTRIB_ARRAY_POINTER), divisors ? get(0x88FE) : 0, +get(gl.VERTEX_ATTRIB_ARRAY_ENABLED), version === 2 ? +get(gl.VERTEX_ATTRIB_ARRAY_INTEGER) : 0]);
    }
    entry.b = gl.getParameter(gl.BLEND) ? [gl.BLEND_EQUATION_RGB, gl.BLEND_SRC_RGB, gl.BLEND_DST_RGB, gl.BLEND_SRC_ALPHA, gl.BLEND_DST_ALPHA].map(key => gl.getParameter(key)) : 0;
    entry.fb = gl.getParameter(gl.FRAMEBUFFER_BINDING) ? 1 : 0;
    programs.push(entry);
  };
  // `gl` where the function belongs to an extension and not to the context itself.
  const before = (object, name, action, gl) => {
    const original = object[name];
    if (original) object[name] = function (...args) { action(gl ?? this, args); return original.apply(this, args); };
  };
  for (const type of [window.WebGLRenderingContext, window.WebGL2RenderingContext]) {
    if (!type) continue;
    const context = type.prototype, { getExtension } = context;
    before(context, 'bindAttribLocation', (gl, [program, location, name]) => { if (!bindings.has(program)) bindings.set(program, []); bindings.get(program).push([location, name]); });
    before(context, 'useProgram', (gl, [program]) => { current.set(gl, program); });
    for (const name of ['drawArrays', 'drawElements', 'drawRangeElements', 'drawArraysInstanced', 'drawElementsInstanced']) before(context, name, note);
    // With WebGL 1 CanvasKit draws instances through this extension.
    context.getExtension = function (name) {
      const extension = getExtension.call(this, name);
      if (extension && name === 'ANGLE_instanced_arrays' && !instancing.has(this)) {
        instancing.add(this);
        for (const draw of ['drawArraysInstancedANGLE', 'drawElementsInstancedANGLE']) before(extension, draw, note, this);
      }
      return extension;
    };
  }
})();
