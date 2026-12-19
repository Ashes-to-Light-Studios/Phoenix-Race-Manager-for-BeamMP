angular.module('beamng.apps')

/**
 * PhoenixRM Tire Wear: this driver's own tires from above, a corner each: the tread
 * left, the temperatures and the grip, and which tires the next pit stop
 * changes. With the driver's Details on, the figures behind them take the
 * car's place, a card a corner.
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
      var SET_TEXT = { all: 'ALL 4', front: 'FRONTS', rear: 'REARS', left: 'LEFTS', right: 'RIGHTS',
        fl: 'FRONT LEFT', fr: 'FRONT RIGHT', rl: 'REAR LEFT', rr: 'REAR RIGHT' };
      var IN_SET = {
        all: { fl: 1, fr: 1, rl: 1, rr: 1 }, front: { fl: 1, fr: 1 }, rear: { rl: 1, rr: 1 },
        left: { fl: 1, rl: 1 }, right: { fr: 1, rr: 1 },
        fl: { fl: 1 }, fr: { fr: 1 }, rl: { rl: 1 }, rr: { rr: 1 }
      };
      // What else race control has on, under the windscreen.
      var FEATURES = [['brakeHeat', 'BRAKES'], ['overheat', 'OVERHEAT'], ['heatWear', 'HOT WEAR'],
        ['resetFresh', 'RESETS'], ['cooling', 'COOLING']];
      // What a driver who has just added the app sees while it is placed.
      var SAMPLE = { on: true, wear: true, warm: true, pit: 'rear', window: { lo: 85, hi: 105, air: 20 }, wheels: [
        { wear: 0.06, zones: [0.08, 0.06, 0.04], grip: 1, front: true, left: true, temp: [96, 93, 90, 94, 93] },
        { wear: 0.09, zones: [0.12, 0.09, 0.06], grip: 1, front: true, right: true, temp: [108, 103, 97, 101, 102] },
        { wear: 0.58, zones: [0.72, 0.57, 0.45], grip: 0.89, left: true, temp: [74, 72, 71, 68, 72] },
        { wear: 0.81, zones: [0.97, 0.8, 0.66], grip: 0.82, right: true, temp: [41, 40, 38, 36, 39] }
      ] };
      // A zone's place among the bands, left to right, and back.
      var ZONES = { l: [2, 1, 0], r: [0, 1, 2] };
      // The heat rows of the details, in the order the car sends them.
      var FLOWS = ['Slip', 'Flex', 'Brake', 'Air', 'Track', 'Conduction'];

      var corners = {};
      var caption = root.querySelector('.rmt-caption');
      var features = root.querySelectorAll('.rmt-feature');
      var preview = true;
      Array.prototype.forEach.call(root.querySelectorAll('.rmt-corner'), function (g) {
        var tire = g.querySelector('.rmt-tire');
        corners[g.getAttribute('data-corner')] = {
          g: g,
          tire: tire,
          bands: g.querySelectorAll('.rmt-band'),
          zoneOf: ZONES[g.getAttribute('data-side')],
          pill: g.querySelector('.rmt-pill'),
          core: g.querySelector('.rmt-core'),
          grooves: g.querySelector('.rmt-grooves'),
          big: g.querySelector('.rmt-big'),
          mid: g.querySelector('.rmt-mid'),
          zones: g.querySelector('.rmt-zones'),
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
        if (!!b.gone !== !!a.gone) { return b.gone ? b : a; }
        if (!!b.flat !== !!a.flat) { return b.flat ? b : a; }
        return (b.grip !== undefined ? b.grip : 1) < (a.grip !== undefined ? a.grip : 1) ? b : a;
      }

      // A zone's wear can pass 1, down to the cords.
      function treadOf(wear) { return Math.max(0, Math.min(1, 1 - (wear || 0))); }
      function wearBand(left) { return left > 0.5 ? 'ok' : left > 0.25 ? 'low' : 'worn'; }
      // Against the working window; cold is under half way there from the air.
      function heatBand(t, win) {
        if (typeof t !== 'number' || !win) { return 'cold'; }
        return t > win.hi ? 'over' : t >= win.lo ? 'hot' : t >= (win.lo + win.air) / 2 ? 'warming' : 'cold';
      }

      function show(on) {
        if (on || preview) { root.classList.remove('rmt-hidden'); } else { root.classList.add('rmt-hidden'); }
      }

      // The figures beside a tire, centered on it whatever number of lines.
      function lines(c, rows) {
        var size = { big: 15, mid: 11, zones: 6.5, small: 7.5 };
        var gap = 3;
        var total = 0;
        rows.forEach(function (r, i) { total += size[r.key] * 0.74 + (i ? gap : 0); });
        var y = c.y + c.h / 2 - total / 2;
        ['big', 'mid', 'zones', 'small'].forEach(function (k) {
          var r = rows.filter(function (x) { return x.key === k; })[0];
          put(c, c[k], k + 'd', 'display', r ? '' : 'none');
        });
        rows.forEach(function (r, i) {
          y += size[r.key] * 0.74 + (i ? gap : 0);
          var el = c[r.key];
          put(c, el, r.key + 'y', 'y', (Math.round(y * 10) / 10).toString());
          if (r.parts) {
            r.parts.forEach(function (p, j) {
              put(c, el.children[j], r.key + 't' + j, 'text', p.text);
              put(c, el.children[j], r.key + 'c' + j, 'class', 'rmt-' + p.tone + '-t');
            });
            return;
          }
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
        // inner, center, outer, core, effective
        var temp = warmOn ? toList(w.temp) : [];
        // Its own window: a treaded tire works cooler than a slick.
        var win = w.window || data.window;
        var hb = heatBand(temp[4], win);
        put(c, c.g, 'pit', 'class', 'rmt-corner' + (pitSet && IN_SET[pitSet] && IN_SET[pitSet][key] ? ' rmt-pit' : ''));
        put(c, c.count, 'n', 'text', n > 1 ? '×' + n : '');
        if (w.flat || w.gone) {
          var lost = w.gone ? 'gone' : 'flat';
          put(c, c.tire, 'cls', 'class', 'rmt-tire rmt-' + lost);
          Array.prototype.forEach.call(c.bands, function (el, i) { put(c, el, 'b' + i + 'disp', 'display', 'none'); });
          put(c, c.grooves, 'grooves', 'display', 'none');
          put(c, c.pill, 'pill', 'display', 'none');
          put(c, c.core, 'core', 'display', 'none');
          lines(c, [{ key: w.gone ? 'mid' : 'big', text: lost.toUpperCase(), tone: lost }]);
          return;
        }
        put(c, c.tire, 'cls', 'class', 'rmt-tire' + (warmOn ? ' rmt-' + hb : ''));
        put(c, c.grooves, 'grooves', 'display', '');
        put(c, c.pill, 'pill', 'display', temp.length ? '' : 'none');
        put(c, c.core, 'core', 'display', temp.length ? '' : 'none');
        if (temp.length) {
          put(c, c.core, 'coret', 'text', Math.round(temp[3]) + '');
          put(c, c.core, 'corec', 'class', 'rmt-core rmt-' + heatBand(temp[3], win) + '-t');
        }
        // The rubber: each third's tread left from the bottom with wear on, full
        // without.
        var inner = c.h - 5, zones = toList(w.zones);
        Array.prototype.forEach.call(c.bands, function (el, i) {
          var z = c.zoneOf[i], leftZ = zones.length ? treadOf(zones[z]) : left;
          var fill = wearOn ? Math.max(1, inner * leftZ) : inner;
          var tone = temp.length ? heatBand(temp[z], win) : wearOn ? wearBand(leftZ) : '';
          put(c, el, 'b' + i + 'disp', 'display', '');
          put(c, el, 'b' + i + 'h', 'height', (Math.round(fill * 10) / 10).toString());
          put(c, el, 'b' + i + 'y', 'y', (Math.round((c.y + 2.5 + inner - fill) * 10) / 10).toString());
          put(c, el, 'b' + i + 'c', 'class', 'rmt-band' + (tone ? ' rmt-' + tone : ''));
        });
        var rows = [];
        if (wearOn) { rows.push({ key: 'big', text: Math.round(left * 100) + '%', tone: wearBand(left) }); }
        if (temp.length) {
          rows.push({ key: wearOn ? 'mid' : 'big', text: Math.round(temp[4]) + '°', tone: hb });
          rows.push({ key: 'zones', parts: c.zoneOf.map(function (z) {
            return { text: Math.round(temp[z]) + '', tone: heatBand(temp[z], win) };
          }) });
        }
        if (typeof w.grip === 'number') {
          rows.push({ key: 'small', text: 'GRIP ' + Math.round(w.grip * 100) + '%' });
        }
        lines(c, rows);
      }

      // ---- The details -----------------------------------------------------
      // Built once, then only text and classes written.
      var box = root.querySelector('.rmt-details');
      var cards = null;
      // Under this scale the cards cannot be read: the car stays, and the line
      // under it asks for a bigger app.
      var DETAILS_MIN = 0.6;
      var detailsTooSmall = false;
      function cell(row, tag) {
        var el = document.createElement(tag || 'td');
        row.appendChild(el);
        return el;
      }
      function buildCards() {
        cards = {};
        ['fl', 'fr', 'rl', 'rr'].forEach(function (k) {
          var el = document.createElement('div');
          el.className = 'rmt-card';
          var card = { el: el, head: document.createElement('b'), grip: document.createElement('div'),
            read: document.createElement('div'), rows: [], cache: {} };
          el.appendChild(card.head);
          el.appendChild(card.grip);
          el.appendChild(card.read);
          var table = document.createElement('table');
          card.table = table;
          var top = document.createElement('tr');
          ['', 'Inner', 'Center', 'Outer', 'Core'].forEach(function (t) { cell(top, 'th').textContent = t; });
          table.appendChild(top);
          ['°C', 'Share', 'Tread'].concat(FLOWS).forEach(function (name) {
            var tr = document.createElement('tr');
            var label = cell(tr);
            label.textContent = name + (FLOWS.indexOf(name) >= 0 ? ' W' : '');
            card.label = card.label || label;
            card.rows.push([cell(tr), cell(tr), cell(tr), cell(tr)]);
            table.appendChild(tr);
          });
          el.appendChild(table);
          box.appendChild(el);
          cards[k] = card;
        });
      }
      function pct(x) { return typeof x === 'number' ? Math.round(x * 100) + '%' : '-'; }
      function whole(x) { return typeof x === 'number' ? Math.round(x).toString().replace('-0', '0') : '-'; }

      function drawCard(k, w, data) {
        var c = cards[k], d = w && w.detail;
        put(c, c.el, 'disp', 'display', d ? '' : 'none');
        if (!d) { return false; }
        var temp = toList(w.temp), share = toList(d.z), watts = toList(d.p), win = w.window || data.window;
        var zones = data.wear !== false ? toList(w.zones) : [];
        // A lost tire has no figures: what it had when it went says nothing.
        ['grip', 'read', 'table'].forEach(function (x) { put(c, c[x], x + 'disp', 'display', w.gone ? 'none' : ''); });
        var pit = typeof data.pit === 'string' && IN_SET[data.pit] && IN_SET[data.pit][k];
        put(c, c.el, 'cls', 'class', 'rmt-card' + (pit ? ' rmt-card-pit' : ''));
        put(c, c.head, 'head', 'text', k.toUpperCase() + (w.gone ? ' · GONE' : w.flat ? ' · FLAT'
          : (data.wear !== false ? ' · tread ' + pct(1 - (w.wear || 0)) : '') + ' · grip ' + pct(w.grip)));
        put(c, c.grip, 'grip', 'text', 'wear ' + pct(d.gw) + ' × heat ' + pct(d.gt)
          + (d.m && d.m !== 'none' ? ' · on ' + (d.m === 'hard' ? 'hard ground' : d.m) : ''));
        put(c, c.label, 'label', 'text', win ? '°C (' + whole(win.lo) + '-' + whole(win.hi) + ')' : '°C');
        put(c, c.read, 'read', 'text', 'camber ' + (d.c || 0).toFixed(1) + '° · load ' + whole(d.q) + ' N · brake '
          + (typeof d.b === 'number' ? whole(d.b) + '°' : '-'));
        for (var z = 0; z < 4; z++) {
          put(c, c.rows[0][z], 't' + z, 'text', whole(temp[z]));
          put(c, c.rows[0][z], 'tc' + z, 'class', temp.length ? 'rmt-' + heatBand(temp[z], win) + '-t' : '');
          put(c, c.rows[1][z], 's' + z, 'text', z < 3 ? pct(share[z]) : '');
          put(c, c.rows[2][z], 'u' + z, 'text', z < 3 ? (zones.length ? pct(treadOf(zones[z])) : '-') : '');
          put(c, c.rows[2][z], 'uc' + z, 'class', z < 3 && zones.length ? 'rmt-' + wearBand(treadOf(zones[z])) + '-t' : '');
          for (var f = 0; f < FLOWS.length; f++) {
            put(c, c.rows[3 + f][z], 'f' + f + z, 'text', whole(watts[f * 4 + z]));
          }
        }
        return true;
      }

      function drawDetails(data, best) {
        var want = !!(data && data.on && data.details);
        detailsTooSmall = false;
        if (want && !cards) { buildCards(); }
        var any = false;
        if (want) { ['fl', 'fr', 'rl', 'rr'].forEach(function (k) { any = drawCard(k, best[k], data) || any; }); }
        box.classList.toggle('rmt-open', any);
        if (any) {
          // INSIDE the app's box, scaled to it: the game clips an app to its box
          // (AppHost.vue, overflow: hidden), so nothing can hang off it.
          var w = root.clientWidth, h = root.clientHeight;
          var scale = Math.min(w / box.offsetWidth, h / box.offsetHeight);
          detailsTooSmall = scale < DETAILS_MIN;
          if (detailsTooSmall) { box.classList.remove('rmt-open'); } else {
            box.style.transform = 'translate(' + (w - box.offsetWidth * scale) / 2 + 'px,'
              + (h - box.offsetHeight * scale) / 2 + 'px) scale(' + scale + ')';
          }
        }
        root.classList.toggle('rmt-detailed', any && !detailsTooSmall);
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
          caption.textContent = 'PHOENIXRM TIRE WEAR';
        } else {
          caption.textContent = pitSet ? 'NEXT STOP: ' + (SET_TEXT[pitSet] || 'TIRES') : '';
        }
        var f = (on && data.features) || {};
        var words = FEATURES.filter(function (x) { return f[x[0]] === true; });
        for (var i = 0; i < features.length; i++) {
          var word = words[i] ? words[i][1] : '';
          if (features[i].textContent !== word) { features[i].textContent = word; }
        }
        drawDetails(data, best);
        if (detailsTooSmall) { caption.textContent = 'DETAILS: ENLARGE THIS APP'; }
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
