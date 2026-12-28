#include <metal_stdlib>
using namespace metal;

// A small path tracer for glass objects on a dark table.
// Every path carries one wavelength once it enters the glass. Red bends less than blue,
// so the coloured edges come from the refraction itself and not from a filter.
//
// The distance formulas for the shapes and the normal are the well-known ones by Inigo Quilez (iquilezles.org).
// The random numbers are PCG by Melissa O'Neill, the hash is from hash-prospector by Chris Wellons.

struct Camera {
  float4 eye, right, up, forward;
  float4 lens;    // tan(fov / 2), aperture radius, focus distance, how far the picture is shifted up
  uint4 frame;    // width, height, index of the pass, paths per pixel in this pass
  uint4 scene;    // object, number of lights, 1 for the furnace test, seed
  float4 values[4];  // what the scene animates
};

struct Light {
  float4 center, u, v;
  float4 color;  // w: where the soft edge starts, 0 is the middle of the light
};

enum Object : uint { ring = 0, disc = 1, dates = 2, building = 3 };

constant float hitDistance = 0.0003;
constant float3 background = float3(0.0024, 0.0024, 0.0026);

// MARK: Random numbers (PCG)

struct Random {
  uint state;
  float next() {
    state = state * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return float((word >> 22u) ^ word) * 2.3283064365e-10f;
  }
};

static uint hash(uint x) {
  x ^= x >> 16;
  x *= 0x7feb352du;
  x ^= x >> 15;
  x *= 0x846ca68bu;
  return x ^ (x >> 16);
}

// MARK: Shapes, as signed distances

static float box(float2 p, float2 halfSize, float radius) {
  float2 q = abs(p) - halfSize + radius;
  return min(max(q.x, q.y), 0.0f) + length(max(q, 0.0f)) - radius;
}

/// A flat shape with a height and round edges.
static float extrude(float d, float z, float halfHeight, float radius) {
  float2 w = float2(d + radius, abs(z) - halfHeight + radius);
  return min(max(w.x, w.y), 0.0f) + length(max(w, 0.0f)) - radius;
}

static float flatRing(float3 p, float radius, float halfWidth, float z, float halfHeight, float edge) {
  return extrude(abs(length(p.xy) - radius) - halfWidth, p.z - z, halfHeight, edge);
}

/// One date on the timeline. values: middle, half of the length, height above the table.
static float dateBlock(float3 p, float4 v) {
  float2 halfSize = float2(v.y, 2.4);
  return extrude(box(p.xy - float2(v.x, 0), halfSize, min(1.0f, v.y * 0.6f)), p.z - 1.45 - v.z, 1.4, min(0.45f, v.y * 0.5f));
}

constant float roof = 1.345;

/// The rooms of the building: they give light and are not glass.
static float rooms(float3 p) { return flatRing(p, 12, 1.25, 0.69, 0.67, 0.03); }

static float glass(float3 p, constant Camera &camera) {
  switch (camera.scene.x) {
    case ring: return flatRing(p, 11, 2.1, 1.55, 1.5, 0.55);
    case disc: return flatRing(p, 12, 1.75, 0.86, 0.82, 0.32);
    case dates: return min(dateBlock(p, camera.values[0]), dateBlock(p, camera.values[1]));
    default: {
      // Three equal floors: only the nearest one matters, so the loop is not needed.
      float floor = clamp(round((p.z - 0.10) / 0.46), 0.0f, 2.0f);
      return min(flatRing(p, 12, 1.95, 1.48, 0.10, 0.06), flatRing(p, 12, 1.7, 0.10 + 0.46 * floor, 0.07, 0.06));
    }
  }
}

static float3 glassNormal(float3 p, constant Camera &camera) {
  float2 e = float2(0.0012, -0.0012);
  return normalize(e.xyy * glass(p + e.xyy, camera) + e.yyx * glass(p + e.yyx, camera) +
                   e.yxy * glass(p + e.yxy, camera) + e.xxx * glass(p + e.xxx, camera));
}

/// The distance to the next surface, or -1. `side` is -1 when the ray is inside the glass.
static float march(float3 o, float3 d, float end, float side, constant Camera &camera) {
  float reach = camera.scene.x == dates ? 32 : 14;
  float3 a = (float3(-reach, -14, -0.01) - o) / d, b = (float3(reach, 14, camera.scene.x == dates ? 24 : 5) - o) / d;
  float3 lo = min(a, b), hi = max(a, b);
  float near = max(max(lo.x, lo.y), max(lo.z, 0.0f)), far = min(min(hi.x, min(hi.y, hi.z)), end);
  if (near >= far) return -1;
  bool lit = camera.scene.x == building && side > 0;
  float t = near;
  for (int i = 0; i < 400 && t < far; i++) {
    float3 p = o + d * t;
    float s = glass(p, camera) * side;
    if (lit) s = min(s, rooms(p));
    if (s < hitDistance) return t;
    t += s;
  }
  return -1;
}

// MARK: Lights

static float hit(constant Light &light, float3 o, float3 d) {
  float3 n = normalize(cross(light.u.xyz, light.v.xyz));
  float c = dot(n, d);
  if (abs(c) < 1e-5) return -1;
  float t = dot(light.center.xyz - o, n) / c;
  if (t < 1e-3) return -1;
  float3 p = o + d * t - light.center.xyz;
  bool inside = abs(dot(p, light.u.xyz)) < length_squared(light.u.xyz) &&
                abs(dot(p, light.v.xyz)) < length_squared(light.v.xyz);
  return inside ? t : -1;
}

static float3 color(constant Light &light, float3 p) {
  float3 q = p - light.center.xyz;
  float2 at = float2(dot(q, light.u.xyz) / length_squared(light.u.xyz), dot(q, light.v.xyz) / length_squared(light.v.xyz));
  float2 fade = smoothstep(1.0f, light.color.w, abs(at));
  return light.color.rgb * fade.x * fade.y;
}

// MARK: The path

struct Result {
  float3 light, albedo, normal;  // the last two describe the first surface, for the denoiser
};

/// Light from the windows. values[0]: how far around the ring the lights are on, brightness.
static float3 windows(float3 p, constant Camera &camera) {
  float around = fract(atan2(p.y, p.x) / (2 * M_PI_F) + 1.0), turn = around * 132;
  float edge = abs(fract(turn) - 0.5), level = saturate(fract((p.z - 0.10) / 0.46));
  uint room = uint(turn) * 7 + uint(max(p.z, 0.0f) / 0.46);
  float differs = float(hash(room)) * 2.3283e-10, order = around + 0.10 * (float(hash(room + 9000)) * 2.3283e-10);
  float on = smoothstep(0.0f, 0.02f, camera.values[0].x * 1.14 - order);
  return float3(1.0, 0.36, 0.10) * 1.5 * camera.values[0].y * on * (0.7 + 0.3 * differs) *
         smoothstep(0.5f, 0.45f, edge) * (0.12 + 0.9 * pow(level, 1.6f));
}

static Result path(float3 o, float3 d, float wavelength, thread Random &random, texture2d<float> table,
                   constant Camera &camera, constant Light *lights) {
  constexpr sampler smooth(filter::linear, address::clamp_to_zero);
  Result out = {float3(0), float3(0), float3(0)};
  float3 weight = 1;
  // One wavelength seen by the three kinds of cones. The three add up to white.
  float3 tint = 3 * float3(saturate(wavelength - 1.5), saturate(1 - abs(wavelength - 1.5)), saturate(1.5 - wavelength));
  // About four times the spread of ordinary optical glass, so that the colours are easy to see.
  float index = 1.50 + 0.022 * (1.5 - wavelength);
  bool split = false, inside = false, furnace = camera.scene.z == 1;
  // A choice, not physics: a path meets the lamps only after glass or the roof. So the table stays dark
  // and shows the glass, but no large white lamps.
  bool seesLights = false;

  for (int depth = 0; depth < 18; depth++) {
    float toTable = d.z < -1e-5 ? -o.z / d.z : 1e9;
    float toObject = march(o, d, min(toTable, 400.0f), inside ? -1.0 : 1.0, camera);
    bool missed = toObject < 0;
    float t = missed ? toTable : toObject;

    if (furnace && (missed || (!inside && camera.scene.x == building && rooms(o + d * t) < glass(o + d * t, camera)))) {
      out.light += weight;
      break;
    }

    if (!inside && seesLights) {
      for (uint i = 0; i < camera.scene.y; i++) {
        float at = hit(lights[i], o, d);
        if (at > 0 && at < t) out.light += weight * color(lights[i], o + d * at);
      }
    }
    if (missed && toTable > 1e8) { out.light += weight * background; break; }

    float3 p = o + d * t;
    if (inside && !furnace) {  // glass takes some light on the way: a little for clear glass, a lot for coloured
      float3 absorption = float3(0.016, 0.010, 0.008);
      if (camera.scene.x == dates) {
        bool first = dateBlock(o, camera.values[0]) < dateBlock(o, camera.values[1]);
        absorption = first ? float3(0.50, 0.13, 0.015) : float3(0.012, 0.13, 0.62);
      }
      weight *= exp(-t * absorption);
    }

    if (missed) {  // the table: a dark, slightly rough mirror with a scale that glows
      if (depth == 0) { out.albedo = 0.05; out.normal = float3(0, 0, 1); }
      if (camera.scene.x == dates && camera.values[2].x > 0) {
        float3 ink = table.sample(smooth, float2(p.x / 60 + 0.5, 0.5 - p.y / 15)).rgb;
        out.light += weight * ink * camera.values[2].x;
        if (depth == 0) out.albedo += ink;
      }
      if (random.next() < smoothstep(34.0f, 110.0f, length(p.xy))) { out.light += weight * background; break; }
      float fresnel = 0.04 + 0.96 * pow(1 - max(-d.z, 0.0f), 5.0f), mirror = clamp(fresnel / (fresnel + 0.012f), 0.1f, 0.95f);
      float angle = 2 * M_PI_F * random.next();
      if (random.next() < mirror) {
        weight *= fresnel / mirror;
        float rough = 0.045 * sqrt(-log(max(random.next(), 1e-6f)));
        d = reflect(d, normalize(float3(rough * cos(angle), rough * sin(angle), 1)));
        if (d.z <= 0) break;
      } else {
        weight *= 0.010 / (1 - mirror) * (1 - fresnel);
        float z = random.next(), r = sqrt(z);
        d = float3(r * cos(angle), r * sin(angle), sqrt(1 - z));
      }
      o = p + float3(0, 0, 0.002);
    } else if (camera.scene.x == building && !inside && rooms(p) < glass(p, camera)) {
      if (p.z < roof) {
        float3 light = windows(p, camera);
        out.light += weight * light;
        if (depth == 0) { out.albedo = saturate(light); out.normal = float3(normalize(p.xy), 0); }
        break;
      }
      // The roof reflects the evening sky.
      float fresnel = 0.05 + 0.95 * pow(1 - max(-d.z, 0.0f), 5.0f), mirror = max(fresnel, 0.1f);
      if (random.next() > mirror) break;
      weight *= fresnel / mirror;
      d = reflect(d, normalize(float3(0.02 * (random.next() - 0.5), 0.02 * (random.next() - 0.5), 1)));
      o = p + float3(0, 0, 0.002);
      seesLights = true;
    } else {  // glass: reflect or refract, by chance, as often as Fresnel says
      float3 n = glassNormal(p, camera);
      if (inside) n = -n;
      if (depth == 0) { out.albedo = 1; out.normal = n; }
      float c = max(-dot(d, n), 0.0f), eta = inside ? index : 1 / index, k = 1 - eta * eta * (1 - c * c), reflected = 1;
      if (k > 0) {
        float ct = sqrt(k), n1 = inside ? index : 1.0, n2 = inside ? 1.0 : index;
        float s = (n1 * c - n2 * ct) / (n1 * c + n2 * ct), q = (n1 * ct - n2 * c) / (n1 * ct + n2 * c);
        reflected = 0.5 * (s * s + q * q);
      }
      seesLights = true;
      if (random.next() < reflected) {
        d = reflect(d, n);
        o = p + n * 0.0012;
      } else {
        if (!split) { weight *= tint; split = true; }
        d = normalize(eta * d + (eta * c - sqrt(max(k, 0.0f))) * n);
        o = p - n * 0.0012;
        inside = !inside;
      }
    }

    if (depth > 6) {  // Russian roulette: weak paths end early, the others count for more
      float alive = clamp(max3(weight.x, weight.y, weight.z), 0.05f, 1.0f);
      if (random.next() > alive) break;
      weight /= alive;
    }
  }
  return out;
}

kernel void trace(texture2d<float, access::read_write> light [[texture(0)]],
                  texture2d<float, access::read_write> albedo [[texture(1)]],
                  texture2d<float, access::read_write> normals [[texture(2)]],
                  texture2d<float> table [[texture(3)]],
                  constant Camera &camera [[buffer(0)]], constant Light *lights [[buffer(1)]],
                  uint2 pixel [[thread_position_in_grid]]) {
  Result sum = {float3(0), float3(0), float3(0)};
  uint count = camera.frame.w;
  for (uint s = 0; s < count; s++) {
    Random random {hash(pixel.x + hash(pixel.y + hash(camera.frame.z * 64 + s + hash(camera.scene.w))))};
    float2 jitter = float2(random.next() + random.next() - 1, random.next() + random.next() - 1) * 0.75 + 0.5;
    float2 size = float2(camera.frame.xy);
    float2 uv = ((float2(pixel) + jitter) / size * 2 - 1) * float2(1, -size.y / size.x) * camera.lens.x;
    uv.y -= camera.lens.w * camera.lens.x;
    float3 d = normalize(camera.forward.xyz + uv.x * camera.right.xyz + uv.y * camera.up.xyz);
    float3 focus = camera.eye.xyz + d * (camera.lens.z / dot(d, camera.forward.xyz));
    float angle = 2 * M_PI_F * random.next(), r = sqrt(random.next()) * camera.lens.y;
    float3 o = camera.eye.xyz + (cos(angle) * camera.right.xyz + sin(angle) * camera.up.xyz) * r;
    float wavelength = (float(s) + random.next()) / float(count) * 3;
    Result one = path(o, normalize(focus - o), wavelength, random, table, camera, lights);
    sum.light += one.light;
    sum.albedo += one.albedo;
    sum.normal += one.normal;
  }
  light.write(light.read(pixel) + float4(sum.light, count), pixel);
  albedo.write(albedo.read(pixel) + float4(sum.albedo, count), pixel);
  normals.write(normals.read(pixel) + float4(sum.normal, count), pixel);
}
