      // ------------------------------------------------------------------
      // 2D track preview (the selected layout from above)
      // ------------------------------------------------------------------
      function selectedLayout() {
        for (var i = 0; i < $scope.layouts.length; i++) {
          if ($scope.layouts[i].name === $scope.layoutUi.selected) { return $scope.layouts[i]; }
        }
        return null;
      }

      // The canvas lives inside the ng-if editor panel, so drawing is deferred
      // a tick to run after Angular has (re)inserted it into the DOM.
      function schedulePreview() {
        setTimeout(function () {
          try {
            drawPreview();
          } catch (e) {
            console.error('[PhoenixRM] Track preview draw failed:', e);
          }
        }, 0);
      }

      // ------------------------------------------------------------------
      // Record Map (trackmap.lua): where a recording stands, pushed on change.
      // ------------------------------------------------------------------
      $scope.trackMapUi = { state: 'off', gate: null, gates: 0, extra: null, saved: [] };
      $scope.trackMapRecord = function () {
        bngApi.engineLua('raceManager.trackMapRecord()');
      };
      $scope.trackMapLabel = function () {
        var t = $scope.trackMapUi;
        if (t.state === 'off') { return 'the lap and extra routes of the loaded layout'; }
        var now = t.extra ? 'recording ' + t.extra
          : (t.gate ? 'lap: gate ' + t.gate + ' of ' + t.gates : 'drive the lap or an extra route');
        return now + (t.saved.length ? ' · kept: ' + t.saved.join(', ') : '');
      };
      $scope.$on('RaceManagerTrackMapRec', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          $scope.trackMapUi.state = data.state || 'off';
          $scope.trackMapUi.gate = data.gate || null;
          $scope.trackMapUi.gates = data.gates || 0;
          $scope.trackMapUi.extra = data.extra || null;
          $scope.trackMapUi.saved = toArray(data.saved);
        });
      });

      function drawPreview() {
        var canvas = $element[0].querySelector('.rm-preview-canvas');
        if (!canvas) {
          console.log('[PhoenixRM] Preview: canvas not in the DOM (editor panel closed), skipping');
          return;
        }
        var ctx = canvas.getContext('2d');
        var W = canvas.width, H = canvas.height;
        ctx.clearRect(0, 0, W, H);

        var layout = selectedLayout();
        var raw = layout ? toArray(layout.checkpoints) : [];
        // Coerce and validate every coordinate: a single null/undefined/NaN
        // point would otherwise poison the bounding box and blank the map.
        var cps = [];
        raw.forEach(function (p, i) {
          var x = p && Number(p.x), y = p && Number(p.y);
          if (p == null || !isFinite(x) || !isFinite(y)) {
            console.warn('[PhoenixRM] Preview: checkpoint ' + (i + 1)
              + ' has invalid coordinates, skipping it:', p);
            return;
          }
          cps.push({ x: x, y: y, hx: Number(p.hx) || 0, hy: Number(p.hy) || 0 });
        });
        console.log('[PhoenixRM] Preview: layout "' + (layout ? layout.name : '(none selected)')
          + '", ' + cps.length + '/' + raw.length + ' drawable checkpoint(s)');
        // The recorded map (Record Map), flat [x1, y1, x2, y2, ...]: the road
        // itself, drawn in place of the straight lines between gates.
        function toPoints(f) {
          var out = [];
          f = toArray(f);
          for (var qi = 0; qi + 1 < f.length; qi += 2) {
            var qx = Number(f[qi]), qy = Number(f[qi + 1]);
            if (isFinite(qx) && isFinite(qy)) { out.push({ x: qx, y: qy }); }
          }
          return out;
        }
        var road = layout ? toPoints(layout.outline) : [];
        // Recorded extras (the pit lane, the joker, branches), thin, under it.
        var extraRoads = layout ? toArray(layout.paths).map(function (x) {
          return toPoints(x && x.points);
        }).filter(function (pts) { return pts.length > 1; }) : [];

        if (!cps.length) {
          ctx.fillStyle = 'rgba(154, 160, 166, 0.7)';
          ctx.font = '11px "Noto Sans", sans-serif';
          ctx.textAlign = 'center';
          ctx.fillText($scope.layouts.length ? 'Select a layout to preview' : 'No saved layouts', W / 2, H / 2);
          return;
        }

        // Normalize world X/Y into the canvas: fit the track's bounding box,
        // preserve aspect ratio, center it, and flip Y (world north = up).
        var pad = 16;
        var minX = Infinity, maxX = -Infinity, minY = Infinity, maxY = -Infinity;
        cps.concat(road, [].concat.apply([], extraRoads)).forEach(function (p) {
          if (p.x < minX) { minX = p.x; }
          if (p.x > maxX) { maxX = p.x; }
          if (p.y < minY) { minY = p.y; }
          if (p.y > maxY) { maxY = p.y; }
        });
        var spanX = (maxX - minX) || 1;
        var spanY = (maxY - minY) || 1;
        var scale = Math.min((W - 2 * pad) / spanX, (H - 2 * pad) / spanY);
        if (!isFinite(scale) || scale <= 0) {
          console.error('[PhoenixRM] Preview: degenerate scale (' + scale
            + ') from bounds x[' + minX + ',' + maxX + '] y[' + minY + ',' + maxY + ']');
          return;
        }
        var ox = (W - spanX * scale) / 2;
        var oy = (H - spanY * scale) / 2;
        function px(p) { return ox + (p.x - minX) * scale; }
        function py(p) { return H - (oy + (p.y - minY) * scale); }

        // A recorded line with its corners rounded, as the Mini-Map draws it
        // (trackmap.lua smoothWith): each cut from up to 10 m before to 10 m after.
        function trace(pts, closed) {
          var n = pts.length;
          if (closed && n > 2 && Math.abs(pts[n - 1].x - pts[0].x) + Math.abs(pts[n - 1].y - pts[0].y) <= 0.05) { n--; }
          if (n < 3) {
            ctx.moveTo(px(pts[0]), py(pts[0]));
            for (var a = 1; a < n; a++) { ctx.lineTo(px(pts[a]), py(pts[a])); }
            return;
          }
          function at(i) { return pts[(i + n) % n]; }
          function len(p, q) { return Math.sqrt((q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)); }
          function toward(p, q, r) {
            var l = len(p, q) || 1;
            return { x: p.x + (q.x - p.x) / l * r, y: p.y + (q.y - p.y) / l * r };
          }
          function corner(i, first) {
            var v = at(i), b = at(i - 1), f = at(i + 1);
            var r = Math.min(10, len(b, v) / 2, len(v, f) / 2);
            var s = toward(v, b, r), e = toward(v, f, r);
            if (first) { ctx.moveTo(px(s), py(s)); } else { ctx.lineTo(px(s), py(s)); }
            ctx.quadraticCurveTo(px(v), py(v), px(e), py(e));
          }
          if (closed) {
            for (var c = 0; c < n; c++) { corner(c, c === 0); }
            ctx.closePath();
          } else {
            ctx.moveTo(px(pts[0]), py(pts[0]));
            for (var k = 1; k < n - 1; k++) { corner(k, false); }
            ctx.lineTo(px(pts[n - 1]), py(pts[n - 1]));
          }
        }

        extraRoads.forEach(function (pts) {
          ctx.beginPath();
          trace(pts, false);
          ctx.strokeStyle = 'rgba(232, 234, 237, 0.4)';
          ctx.lineWidth = 2;
          ctx.lineJoin = 'round';
          ctx.stroke();
        });
        if (road.length > 1) {
          ctx.beginPath();
          trace(road, !layout.pointToPoint);
          ctx.strokeStyle = 'rgba(232, 234, 237, 0.75)';
          ctx.lineWidth = 3;
          ctx.lineJoin = 'round';
          ctx.stroke();
        } else if (cps.length > 1) {
          // No map: connect the gates in driving order and close the lap (the
          // route is a circuit - after the last gate you cross gate 1 again).
          ctx.beginPath();
          ctx.moveTo(px(cps[0]), py(cps[0]));
          for (var i = 1; i < cps.length; i++) { ctx.lineTo(px(cps[i]), py(cps[i])); }
          ctx.closePath();
          ctx.strokeStyle = 'rgba(232, 234, 237, 0.75)';
          ctx.lineWidth = 2;
          ctx.lineJoin = 'round';
          ctx.stroke();
        }

        // Regular checkpoints: orange dots. Last checkpoint = start/finish.
        for (var j = 0; j < cps.length - 1; j++) {
          ctx.beginPath();
          ctx.arc(px(cps[j]), py(cps[j]), 3, 0, Math.PI * 2);
          ctx.fillStyle = '#ff6600';
          ctx.fill();
        }

        // Start/finish gate: green line drawn perpendicular to the stored
        // heading, using the layout's real gate width (min length so it stays
        // visible on huge tracks). World-Y flip also mirrors the perpendicular.
        var sf = cps[cps.length - 1];
        var hx = sf.hx || 0, hy = sf.hy || 1;
        var half = Math.max(((layout.width || 20) / 2) * scale, 6);
        var rx = hy, ry = -hx;  // right-hand perpendicular in world XY
        ctx.beginPath();
        ctx.moveTo(px(sf) - rx * half, py(sf) + ry * half);
        ctx.lineTo(px(sf) + rx * half, py(sf) - ry * half);
        ctx.strokeStyle = '#34a853';
        ctx.lineWidth = 4;
        ctx.lineCap = 'round';
        ctx.stroke();

        // Branch gates: a dashed spur to the checkpoint each one is another way
        // through, not a second ring.
        var alts = toArray(layout.branches);
        ctx.save();
        ctx.setLineDash([5, 4]);
        ctx.strokeStyle = 'rgba(51, 217, 242, 0.85)';
        ctx.lineWidth = 2;
        alts.forEach(function (g) {
          var gx = Number(g.x), gy = Number(g.y), sl = Number(g.slot);
          if (!isFinite(gx) || !isFinite(gy) || !isFinite(sl)) { return; }
          var pt = { x: gx, y: gy };
          var main = cps[sl - 1];
          if (main) {
            ctx.beginPath();
            ctx.moveTo(px(main), py(main));
            ctx.lineTo(px(pt), py(pt));
            ctx.stroke();
          }
          ctx.beginPath();
          ctx.arc(px(pt), py(pt), 3, 0, Math.PI * 2);
          ctx.fillStyle = '#33d9f2';
          ctx.fill();
        });
        ctx.restore();

        // Gate count caption in the corner.
        ctx.fillStyle = 'rgba(154, 160, 166, 0.8)';
        ctx.font = '10px "Noto Sans", sans-serif';
        ctx.textAlign = 'left';
        ctx.fillText(cps.length + ' gates'
          + (alts.length ? ' · ' + alts.length + ' branch' + (alts.length === 1 ? '' : 'es') : '')
          + (road.length > 1 ? ' · map' : '')
          + (extraRoads.length ? ' + ' + extraRoads.length + ' route' + (extraRoads.length === 1 ? '' : 's') : '')
          + ' · ' + (layout.map || ''), 6, H - 6);
      }
