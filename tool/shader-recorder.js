// Runs in the page before the app and notes every shader program the first time it is drawn with:
// sources, vertex layout and blend mode. Only a development tool (tool/shader-seed.mjs); the app
// itself never carries it. Result: `window.shaderPrograms`.
(() => {
  'use strict';
  const gl2 = WebGL2RenderingContext.prototype, bindings = new WeakMap(), current = new WeakMap(), drawn = new WeakSet();
  const programs = window.shaderPrograms = [];
  const before = (name, note) => { const original = gl2[name]; gl2[name] = function (...args) { note(this, args); return original.apply(this, args); }; };
  before('bindAttribLocation', (gl, [program, location, name]) => { if (!bindings.has(program)) bindings.set(program, []); bindings.get(program).push([location, name]); });
  before('useProgram', (gl, [program]) => { current.set(gl, program); });
  const note = (gl, [mode]) => {
    const program = current.get(gl);
    if (!program || drawn.has(program)) return;
    drawn.add(program);
    const entry = { a: [], m: mode, t: Math.round(performance.now()) };
    for (const shader of gl.getAttachedShaders(program)) { const source = gl.getShaderSource(shader); entry[source.includes('gl_Position') ? 'v' : 'f'] = source; }
    for (const [location, name] of bindings.get(program) ?? []) {
      const get = key => gl.getVertexAttrib(location, key);
      entry.a.push([location, name, get(gl.VERTEX_ATTRIB_ARRAY_SIZE), get(gl.VERTEX_ATTRIB_ARRAY_TYPE), +get(gl.VERTEX_ATTRIB_ARRAY_NORMALIZED), get(gl.VERTEX_ATTRIB_ARRAY_STRIDE), gl.getVertexAttribOffset(location, gl.VERTEX_ATTRIB_ARRAY_POINTER), get(gl.VERTEX_ATTRIB_ARRAY_DIVISOR), +get(gl.VERTEX_ATTRIB_ARRAY_ENABLED), +get(gl.VERTEX_ATTRIB_ARRAY_INTEGER)]);
    }
    entry.b = gl.getParameter(gl.BLEND) ? [gl.BLEND_EQUATION_RGB, gl.BLEND_SRC_RGB, gl.BLEND_DST_RGB, gl.BLEND_SRC_ALPHA, gl.BLEND_DST_ALPHA].map(key => gl.getParameter(key)) : 0;
    entry.fb = gl.getParameter(gl.FRAMEBUFFER_BINDING) ? 1 : 0;
    programs.push(entry);
  };
  for (const name of ['drawArrays', 'drawElements', 'drawRangeElements', 'drawArraysInstanced', 'drawElementsInstanced']) before(name, note);
})();
