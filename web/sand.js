// Sand over the page background: the design's green-to-red gradient with grain on top, laid out as a faint grid
// of Ping's one-second squares. Squares near the mouse light up at random and fade. Without WebGL, the CSS
// background shows.
(() => {
  const TRAIL = 12;
  const canvas = document.querySelector('.sand');
  const gl = canvas.getContext('webgl', { alpha: false, antialias: false, powerPreference: 'low-power' });
  if (!gl) return;

  const vertex = 'attribute vec2 a; void main() { gl_Position = vec4(a, 0., 1.); }';
  const fragment = `
    precision highp float;
    uniform vec2 size;
    uniform vec4 trail[${TRAIL}]; // xy: where the mouse was, z: seconds ago, w: random seed

    float hash(vec2 p) {
      vec3 q = fract(p.xyx * .1031);
      q += dot(q, q.yzx + 33.33);
      return fract((q.x + q.y) * q.z);
    }
    float noise(vec2 p) {
      vec2 i = floor(p), f = fract(p);
      f = f * f * (3. - 2. * f);
      return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x), f.y);
    }

    void main() {
      vec2 p = vec2(gl_FragCoord.x, size.y - gl_FragCoord.y);

      vec2 cell = floor(p / 18.) * 18. + 9.;
      vec2 corner = max(abs(p - cell) - 4., 0.);
      float square = smoothstep(3.5, 2.5, length(corner));

      float lit = 0.;
      for (int i = 0; i < ${TRAIL}; i++) {
        vec2 d = cell - trail[i].xy;
        float age = trail[i].z;
        float chosen = step(.7, hash(cell + trail[i].w));
        lit = max(lit, chosen * exp(-dot(d, d) / 7000. - age * 1.2) * smoothstep(0., .15, age));
      }

      // The design is an 8x5 grid of colours that change along the diagonal.
      vec2 uv = p / size;
      float drift = noise(p / 260.) + .5 * noise(p / 110.) - .75;
      float s = uv.x * 8. + uv.y * 5. - 1. + drift * 1.8;
      vec3 color = mix(vec3(.106, .227, .125), vec3(.310, .220, .047), smoothstep(5.3, 7.7, s));
      color = mix(color, vec3(.322, .173, .078), smoothstep(7.5, 9.5, s));
      color = mix(color, vec3(.318, .125, .098), smoothstep(9.4, 11.2, s));

      vec2 edge = min(p, size - p);
      color = mix(vec3(.055, .047, .035), color, smoothstep(-50., 80., edge.x) * smoothstep(-50., 80., edge.y));
      color = mix(vec3(.086, .067, .047), color, 1. - .6 * max(0., 1. - p.x / size.x / .57));

      color *= 1. + square * (.1 + lit * .7);
      color *= 1. + (hash(floor(p)) - .5) * .42;
      gl_FragColor = vec4(color, 1.);
    }`;

  const program = gl.createProgram();
  for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    gl.attachShader(program, shader);
  }
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return;
  gl.useProgram(program);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0);
  gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
  const uniform = name => gl.getUniformLocation(program, name);
  const size = uniform('size'), trail = uniform('trail');

  const points = new Float32Array(TRAIL * 4).fill(99);
  let next = 0;

  const draw = () => {
    gl.uniform4fv(trail, points);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };

  // One canvas pixel per CSS pixel: visible grains, and a quarter of the work on Retina.
  new ResizeObserver(() => {
    canvas.width = canvas.clientWidth;
    canvas.height = canvas.clientHeight;
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.uniform2f(size, canvas.width, canvas.height);
    draw();
  }).observe(canvas);
  canvas.hidden = false;

  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;

  // Draws only while squares are lit.
  let last;
  const frame = now => {
    const elapsed = (now - last) / 1000;
    last = now;
    let lit = false;
    for (let i = 2; i < points.length; i += 4) {
      points[i] += elapsed;
      lit ||= points[i] < 5;
    }
    draw();
    running = lit;
    if (lit) requestAnimationFrame(frame);
  };

  let running = false;
  let from;
  addEventListener('pointermove', e => {
    if (from && Math.hypot(e.pageX - from.pageX, e.pageY - from.pageY) < 40) return;
    points.set([e.pageX, e.pageY, 0, Math.random() * 100], next * 4);
    next = (next + 1) % TRAIL;
    if (!running) { running = true; last = performance.now(); requestAnimationFrame(frame); }
    from = e;
  }, { passive: true });
})();
