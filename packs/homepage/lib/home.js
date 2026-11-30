(function () {
  "use strict";
  var one = function (sel) { return document.querySelector(sel); };
  var all = function (sel) { return document.querySelectorAll(sel); };

  // the clocks: the browser's own time zone for the big one, each listed zone from its name
  var big = one("[data-hp-clock]"), date = one("[data-hp-date]"), zone = one("[data-hp-zone]");
  var zones = all("[data-hp-tz]");
  function two(n) { return n < 10 ? "0" + n : "" + n; }
  function wall(tz, d) {
    var o = {};
    new Intl.DateTimeFormat("en-US", {timeZone: tz, hourCycle: "h23", weekday: "short", year: "numeric", month: "numeric", day: "numeric", hour: "numeric", minute: "numeric", second: "numeric"})
      .formatToParts(d).forEach(function (p) { o[p.type] = p.value; });
    return {y: +o.year, mo: +o.month, d: +o.day, h: +o.hour % 24, mi: +o.minute, s: +o.second, wd: o.weekday};
  }
  function offset(tz, d) {
    var w = wall(tz, d);
    return Math.round((Date.UTC(w.y, w.mo - 1, w.d, w.h, w.mi, w.s) - Math.floor(d.getTime() / 1000) * 1000) / 60000);
  }
  function offText(m) {
    if (!m) return "UTC";
    var a = Math.abs(m);
    return "UTC" + (m < 0 ? "-" : "+") + Math.floor(a / 60) + (a % 60 ? ":" + two(a % 60) : "");
  }
  function tick() {
    var d = new Date(), i;
    try {
      if (big) big.textContent = d.toLocaleTimeString([], {hour: "2-digit", minute: "2-digit", second: "2-digit"});
      if (date) date.textContent = d.toLocaleDateString([], {weekday: "long", year: "numeric", month: "long", day: "numeric"});
      if (zone) zone.textContent = Intl.DateTimeFormat().resolvedOptions().timeZone || zone.textContent;
      for (i = 0; i < zones.length; i++) {
        var z = zones[i], tz = z.getAttribute("data-hp-tz"), w = wall(tz, d);
        var ws = +z.getAttribute("data-hp-ws"), we = +z.getAttribute("data-hp-we"), hr = w.h + w.mi / 60;
        z.querySelector(".hp-z-time").textContent = two(w.h) + ":" + two(w.mi);
        z.querySelector(".hp-z-off").textContent = offText(offset(tz, d));
        z.querySelector('[data-kind="day"]').textContent = hr >= 6 && hr < 18 ? "day" : "night";
        var work = hr >= ws && hr < we && w.wd !== "Sat" && w.wd !== "Sun", wk = z.querySelector('[data-kind="work"]');
        wk.textContent = work ? "working hours" : "outside working hours";
        wk.setAttribute("data-on", work ? "true" : "false");
      }
    } catch (err) { /* an Intl that cannot do this: the server's times stay */ }
  }
  if (big || zones.length) { tick(); setInterval(tick, 1000); }

  // search: hides what does not match, on this page only; nothing is sent
  var box = one("[data-hp-search]"), count = one("[data-hp-count]"), items = all("[data-hp-item]");
  var nojs = all(".hp-nojs");
  for (var n = 0; n < nojs.length; n++) nojs[n].hidden = true;
  if (box) {
    box.addEventListener("input", function () {
      var q = box.value.trim().toLowerCase(), shown = 0;
      for (var i = 0; i < items.length; i++) {
        var hit = !q || (items[i].getAttribute("data-hp-text") || "").indexOf(q) >= 0;
        items[i].hidden = !hit;
        if (hit) shown++;
      }
      if (count) count.textContent = q ? shown + " of " + items.length + " shown" : "";
    });
  }

  // the live page redraws itself
  var live = one("[data-hp-refresh]");
  if (live) {
    var secs = +live.getAttribute("data-hp-refresh") || 30;
    setInterval(function () { if (!document.hidden) location.reload(); }, secs * 1000);
  }
})();
