angular.module('beamng.apps')

/**
 * PhoenixRM Mini-Map: the loaded track from above, north up, with every car on it.
 *
 * NO ANGULAR BINDINGS. lua/ge/extensions/raceManager/trackmap.lua pushes
 * RaceManagerTrackMap five times a second while this app is on screen: the cars
 * every time, the shape only when it changed. The app keeps that going with a
 * ping (trackMapOpen) every PING_MS; Lua stops pushing a few seconds after the
 * last one, so a closed app costs nothing even if $destroy never ran.
 *
 * A PICTURE WITH NO FEED IS CLEARED after STALE_MS, as the radar's is.
 */
.directive('raceManagerTrackMap', [function () {
  return {
    templateUrl: '/ui/modules/apps/RaceManagerMap/app.html',
    replace: true,
    restrict: 'EA',
    scope: true,
    controller: ['$scope', '$element', function ($scope, $element) {
      var root = $element[0];
      var NS = 'http://www.w3.org/2000/svg';
      var POOL = 32;           // markers at most
      var PING_MS = 2000;
      var STALE_MS = 2000;
      var PAD = 0.08;          // of the track's size, round the edge
      var DOT = 0.034;         // marker radius, of the track's size

      var svg = root.querySelector('svg');
      var edge = root.querySelector('.rmtm-edge');
      var road = root.querySelector('.rmtm-road');
      var line = root.querySelector('.rmtm-line');
      var extras = root.querySelector('.rmtm-extras');
      var layer = root.querySelector('.rmtm-cars');
      var caption = root.querySelector('.rmtm-caption');
      var pool = [];
      var free = [];
      var hasShape = false;
      var dot = 10;
      var staleTimer = null;

      function make(tag, cls, parent) {
        var el = document.createElementNS(NS, tag);
        if (cls) { el.setAttribute('class', cls); }
        parent.appendChild(el);
        return el;
      }

      function marker(i) {
        if (pool[i]) { return pool[i]; }
        var g = make('g', 'rmtm-car', layer);
        var c = make('circle', null, g);
        var t = make('text', null, g);
        pool[i] = { g: g, c: c, t: t, cache: {} };
        return pool[i];
      }

      // Set only what changed: five pushes a second, most of them identical.
      function put(m, key, value, fn) {
        if (m.cache[key] === value) { return; }
        m.cache[key] = value;
        fn(value);
      }

      function r1(v) { return Math.round(v * 10) / 10; }

      // LUA SENDS AN EMPTY LIST AS {}, an object: every list from the game is
      // read through this, or one empty one throws and nothing is drawn.
      function toArray(v) {
        if (Array.isArray(v)) { return v; }
        if (v && typeof v === 'object') {
          return Object.keys(v).map(function (k) { return v[k]; });
        }
        return [];
      }

      function setCaption(text) {
        caption.textContent = text || '';
        caption.style.display = text ? '' : 'none';
      }

      // Points are flat [x1, y1, x2, y2, ...], meters; y is negated (north up).
      // `box` grows to hold them.
      function pathData(p, box) {
        var d = '';
        for (var i = 0; i + 1 < p.length; i += 2) {
          var x = Number(p[i]), y = -Number(p[i + 1]);
          if (!isFinite(x) || !isFinite(y)) { continue; }
          if (x < box.minX) { box.minX = x; }
          if (x > box.maxX) { box.maxX = x; }
          if (y < box.minY) { box.minY = y; }
          if (y > box.maxY) { box.maxY = y; }
          d += (d ? ' L ' : 'M ') + r1(x) + ' ' + r1(y);
        }
        return d;
      }

      // The road, once per shape: the extras under it, then the lap.
      function drawShape(s) {
        var box = { minX: Infinity, maxX: -Infinity, minY: Infinity, maxY: -Infinity };
        var d = pathData(toArray(s && s.points), box);
        while (extras.firstChild) { extras.removeChild(extras.firstChild); }
        // Fewer than two drawable points is no track: the box would be Infinity.
        if (d.indexOf(' L ') < 0) {
          hasShape = false;
          edge.setAttribute('d', '');
          road.setAttribute('d', '');
          line.setAttribute('d', '');
          setCaption('NO TRACK LOADED');
          return;
        }
        if (s.closed) { d += ' Z'; }
        toArray(s.paths).forEach(function (x) {
          var xd = x ? pathData(toArray(x.points), box) : '';
          if (!xd) { return; }
          var g = make('g', x.recorded ? null : 'rmtm-sketch', extras);
          make('path', 'rmtm-x-edge', g).setAttribute('d', xd);
          make('path', 'rmtm-x-road', g).setAttribute('d', xd);
        });
        var minX = box.minX, maxX = box.maxX, minY = box.minY, maxY = box.maxY;
        var size = Math.max(maxX - minX, maxY - minY, 50);
        var pad = size * PAD;
        svg.setAttribute('viewBox', r1(minX - pad) + ' ' + r1(minY - pad) + ' '
          + r1(maxX - minX + 2 * pad) + ' ' + r1(maxY - minY + 2 * pad));
        edge.setAttribute('d', d);
        road.setAttribute('d', d);
        // The start/finish line across the road, a little wider than it.
        var l = s.line;
        if (l && isFinite(l.x) && isFinite(l.y)) {
          // Not `|| 1`: a heading due east has hy 0.
          var hx = Number(l.hx), hy = -Number(l.hy);
          if (!isFinite(hx) || !isFinite(hy) || (hx === 0 && hy === 0)) { hx = 0; hy = -1; }
          var n = Math.sqrt(hx * hx + hy * hy);
          var half = size * 0.03;
          var rx = -hy / n * half, ry = hx / n * half;
          var cx = Number(l.x), cy = -Number(l.y);
          line.setAttribute('d', 'M ' + r1(cx - rx) + ' ' + r1(cy - ry) + ' L ' + r1(cx + rx) + ' ' + r1(cy + ry));
        } else {
          line.setAttribute('d', '');
        }
        dot = size * DOT;
        for (var k = 0; k < pool.length; k++) { pool[k].cache = {}; }
        // A new track: every car is placed again, not glided from the old one.
        for (var key in byKey) {
          if (Object.prototype.hasOwnProperty.call(byKey, key)) { release(key); }
        }
        hasShape = true;
        setCaption('');
      }

      // EACH CAR KEEPS ITS MARKER (by vehicle), or an overtake would hand two
      // markers each other's car and both would glide across the map.
      var byKey = {};
      var order = '';

      function release(key) {
        var m = byKey[key];
        delete byKey[key];
        m.g.style.display = 'none';
        m.cache = {};
        free.push(m);
      }

      function drawCars(list) {
        list = hasShape ? toArray(list).slice(0, POOL) : [];
        // The leader on top, ours over everybody.
        list.sort(function (a, b) {
          if (!!a.me !== !!b.me) { return a.me ? 1 : -1; }
          return (b.p || 999) - (a.p || 999);
        });
        var seen = {}, keys = [];
        for (var i = 0; i < list.length; i++) {
          var car = list[i];
          var key = car.v != null ? 'v' + car.v : 'i' + i;
          var m = byKey[key];
          if (!m) {
            m = free.pop() || marker(pool.length);
            byKey[key] = m;
            // Placed, not glided, the first time; gliding from the next push.
            m.g.style.transition = 'none';
            m.fresh = true;
          } else if (m.fresh) {
            m.fresh = false;
            m.g.style.transition = '';
          }
          seen[key] = true;
          keys.push(key);
          m.g.style.display = '';
          put(m, 'pos', car.x + ',' + car.y, function () {
            m.g.style.transform = 'translate(' + car.x + 'px,' + (-car.y) + 'px)';
          });
          put(m, 'r', dot, function (r) {
            m.c.setAttribute('r', r1(r * 10) / 10);
            m.t.setAttribute('font-size', r1(r * 12) / 10);
          });
          var label = car.p ? String(car.p) : (car.n ? String(car.n) : '');
          put(m, 'label', label, function (v) { m.t.textContent = v; });
          put(m, 'me', !!car.me, function (v) { m.g.setAttribute('class', v ? 'rmtm-car rmtm-me' : 'rmtm-car'); });
          put(m, 'color', car.me ? '' : (car.c || ''), function (v) { m.c.style.fill = v; });
        }
        for (var k in byKey) {
          if (Object.prototype.hasOwnProperty.call(byKey, k) && !seen[k]) { release(k); }
        }
        // Stacking is DOM order. Moved only when the order changed: a moved node
        // restarts its glide.
        var now = keys.join('|');
        if (now !== order) {
          order = now;
          for (var j = 0; j < keys.length; j++) { layer.appendChild(byKey[keys[j]].g); }
        }
      }

      $scope.$on('RaceManagerTrackMap', function (event, data) {
        if (!data) { return; }
        if (data.shape) { drawShape(data.shape); }
        drawCars(toArray(data.cars));
        if (staleTimer) { clearTimeout(staleTimer); }
        staleTimer = setTimeout(function () {
          staleTimer = null;
          drawCars([]);
        }, STALE_MS);
      });

      function ping(fresh) {
        if (typeof bngApi !== 'undefined') {
          bngApi.engineLua('raceManager.trackMapOpen(' + (fresh ? 'true' : 'false') + ')');
        }
      }
      ping(true);
      var pinger = setInterval(function () { ping(false); }, PING_MS);

      $scope.$on('$destroy', function () {
        clearInterval(pinger);
        if (staleTimer) { clearTimeout(staleTimer); }
        if (typeof bngApi !== 'undefined') { bngApi.engineLua('raceManager.trackMapClose()'); }
      });
    }]
  };
}]);
