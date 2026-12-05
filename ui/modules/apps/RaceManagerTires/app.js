angular.module('beamng.apps')

/**
 * Tires (PRM): this driver's own tires from above, a corner each: the tread
 * left, the heat and the grip, and which tires the next pit stop changes.
 *
 * NO ANGULAR BINDINGS. lua/ge/extensions/raceManager/tires.lua pushes
 * RaceManagerTires twice a second while the server has tire wear or warm-up
 * on (the main panel's TIRES readout hears the same push). Each push is written
 * straight into the SVG; nothing here is watched or starts a digest.
 *
 * A corner with more than one tire (duals, a second rear axle) shows its
 * worst one, a flat first, then the least grip, with how many it stands for.
 */
.directive('raceManagerTires', [function () {
  return {
    templateUrl: '/ui/modules/apps/RaceManagerTires/app.html',
    replace: true,
    restrict: 'EA',
    scope: true,
    controller: ['$scope', '$element', function ($scope, $element) {
      var root = $element[0];
      var PREVIEW_MS = 6000;
      // Heat 0 shows 20 degrees, working heat (1) 90: the same as the panel.
      var T_COLD = 20, T_SPAN = 70;
      var SET_TEXT = { all: 'ALL 4', front: 'FRONTS', rear: 'REARS', left: 'LEFTS', right: 'RIGHTS',
        fl: 'FRONT LEFT', fr: 'FRONT RIGHT', rl: 'REAR LEFT', rr: 'REAR RIGHT' };
      var IN_SET = {
        all: { fl: 1, fr: 1, rl: 1, rr: 1 }, front: { fl: 1, fr: 1 }, rear: { rl: 1, rr: 1 },
        left: { fl: 1, rl: 1 }, right: { fr: 1, rr: 1 },
        fl: { fl: 1 }, fr: { fr: 1 }, rl: { rl: 1 }, rr: { rr: 1 }
      };
      // What a driver who has just added the app sees while it is placed.
      var SAMPLE = { on: true, wear: true, warm: true, pit: 'rear', wheels: [
        { wear: 0.06, heat: 1.05, grip: 1, front: true, left: true },
        { wear: 0.09, heat: 0.92, grip: 0.98, front: true, right: true },
        { wear: 0.58, heat: 0.7, grip: 0.89, left: true },
        { wear: 0.81, heat: 0.3, grip: 0.82, right: true }
      ] };

      var corners = {};
      var caption = root.querySelector('.rmt-caption');
      var preview = true;
      Array.prototype.forEach.call(root.querySelectorAll('.rmt-corner'), function (g) {
        var tire = g.querySelector('.rmt-tire');
        corners[g.getAttribute('data-corner')] = {
          g: g,
          tire: tire,
          tread: g.querySelector('.rmt-tread'),
          grooves: g.querySelector('.rmt-grooves'),
          big: g.querySelector('.rmt-big'),
          mid: g.querySelector('.rmt-mid'),
          small: g.querySelector('.rmt-small'),
          count: g.querySelector('.rmt-count'),
          y: parseFloat(tire.getAttribute('y')),
          h: parseFloat(tire.getAttribute('height')),
          cache: {}
        };
      });

      // Write only what changed: most pushes move a figure or two.
      function put(c, el, key, name, value) {
        if (c.cache[key] === value) { return; }
        c.cache[key] = value;
        if (name === 'text') { el.textContent = value; } else if (name === 'display') {
          el.style.display = value;
        } else { el.setAttribute(name, value); }
      }

      // An empty Lua list arrives as {}.
      function toList(x) {
        if (Array.isArray(x)) { return x; }
        if (!x || typeof x !== 'object') { return []; }
        return Object.keys(x).map(function (k) { return x[k]; });
      }

      function cornerOf(w) {
        return (w.front ? 'f' : 'r') + (w.right && !w.left ? 'r' : 'l');
      }

      function worse(a, b) {
        if (!a) { return b; }
        if (!!b.flat !== !!a.flat) { return b.flat ? b : a; }
        return (b.grip !== undefined ? b.grip : 1) < (a.grip !== undefined ? a.grip : 1) ? b : a;
      }

      function wearBand(left) { return left > 0.5 ? 'ok' : left > 0.25 ? 'low' : 'worn'; }
      function heatBand(h) { return h < 0.5 ? 'cold' : h < 0.95 ? 'warming' : 'hot'; }

      function show(on) {
        if (on || preview) { root.classList.remove('rmt-hidden'); } else { root.classList.add('rmt-hidden'); }
      }

      // The figures beside a tire, centered on it whatever number of lines.
      function lines(c, rows) {
        var size = { big: 15, mid: 11, small: 7.5 };
        var gap = 3;
        var total = 0;
        rows.forEach(function (r, i) { total += size[r.key] * 0.74 + (i ? gap : 0); });
        var y = c.y + c.h / 2 - total / 2;
        ['big', 'mid', 'small'].forEach(function (k) {
          var r = rows.filter(function (x) { return x.key === k; })[0];
          put(c, c[k], k + 'd', 'display', r ? '' : 'none');
        });
        rows.forEach(function (r, i) {
          y += size[r.key] * 0.74 + (i ? gap : 0);
          var el = c[r.key];
          put(c, el, r.key + 'y', 'y', (Math.round(y * 10) / 10).toString());
          put(c, el, r.key + 't', 'text', r.text);
          put(c, el, r.key + 'c', 'class', 'rmt-' + r.key + (r.tone ? ' rmt-' + r.tone + '-t' : ''));
        });
      }

      function drawCorner(key, w, n, data, pitSet) {
        var c = corners[key];
        if (!w) {
          put(c, c.g, 'disp', 'display', 'none');
          return;
        }
        put(c, c.g, 'disp', 'display', '');
        var wearOn = data.wear !== false, warmOn = data.warm === true;
        var left = Math.max(0, Math.min(1, 1 - (w.wear || 0)));
        var heat = Math.max(0, w.heat || 0);
        var hb = heatBand(heat);
        put(c, c.g, 'pit', 'class', 'rmt-corner' + (pitSet && IN_SET[pitSet] && IN_SET[pitSet][key] ? ' rmt-pit' : ''));
        put(c, c.count, 'n', 'text', n > 1 ? '×' + n : '');
        if (w.flat) {
          put(c, c.tire, 'cls', 'class', 'rmt-tire rmt-flat');
          put(c, c.tread, 'disp', 'display', 'none');
          put(c, c.grooves, 'disp', 'display', 'none');
          lines(c, [{ key: 'big', text: 'FLAT', tone: 'flat' }]);
          return;
        }
        put(c, c.tire, 'cls', 'class', 'rmt-tire' + (warmOn ? ' rmt-' + hb : ''));
        put(c, c.tread, 'disp', 'display', '');
        put(c, c.grooves, 'disp', 'display', '');
        // The rubber: tread left from the bottom with wear on, full without.
        var inner = c.h - 5;
        var fill = wearOn ? Math.max(1, inner * left) : inner;
        put(c, c.tread, 'h', 'height', (Math.round(fill * 10) / 10).toString());
        put(c, c.tread, 'y', 'y', (Math.round((c.y + 2.5 + inner - fill) * 10) / 10).toString());
        put(c, c.tread, 'tc', 'class', 'rmt-tread' + (wearOn ? ' rmt-' + wearBand(left) : (warmOn ? ' rmt-' + hb : '')));
        var rows = [];
        if (wearOn) { rows.push({ key: 'big', text: Math.round(left * 100) + '%', tone: wearBand(left) }); }
        if (warmOn) {
          rows.push({ key: wearOn ? 'mid' : 'big', text: Math.round(T_COLD + T_SPAN * heat) + '°', tone: hb });
        }
        if (typeof w.grip === 'number') {
          rows.push({ key: 'small', text: 'GRIP ' + Math.round(w.grip * 100) + '%' });
        }
        lines(c, rows);
      }

      function render(data) {
        var on = !!(data && data.on);
        var best = {}, count = {};
        if (on) {
          toList(data.wheels).forEach(function (w) {
            if (!w || typeof w !== 'object') { return; }
            var k = cornerOf(w);
            best[k] = worse(best[k], w);
            count[k] = (count[k] || 0) + 1;
          });
        }
        var pitSet = on && typeof data.pit === 'string' ? data.pit : null;
        ['fl', 'fr', 'rl', 'rr'].forEach(function (k) { drawCorner(k, best[k], count[k] || 0, data || {}, pitSet); });
        if (preview) {
          caption.textContent = 'TIRES (PRM)';
        } else {
          caption.textContent = pitSet ? 'NEXT STOP: ' + (SET_TEXT[pitSet] || 'TIRES') : '';
        }
        show(on && Object.keys(best).length > 0);
      }

      $scope.$on('RaceManagerTires', function (event, data) {
        // The first real tires end the preview.
        if (preview && data && data.on && toList(data.wheels).length) { preview = false; }
        if (!preview) { render(data); }
      });

      // SHOWN FOR A FEW SECONDS WHEN IT LOADS, with sample tires, so a driver
      // who has just added it can see where it went. After that it shows only
      // while there are tires to show.
      render(SAMPLE);
      var previewTimer = setTimeout(function () {
        if (!preview) { return; }
        preview = false;
        render({ on: false });
      }, PREVIEW_MS);
      if (window.bngApi) {
        bngApi.engineLua('if raceManager and raceManager.tiresResend then raceManager.tiresResend() end');
      }

      $scope.$on('$destroy', function () { clearTimeout(previewTimer); });
    }]
  };
}]);
