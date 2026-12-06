(function () {
  "use strict";
  if (document.getElementById("lgp-accessibility-tools")) return;

  const style = document.createElement("style");
  style.textContent = [
    ".lgp-accessibility-trigger{font:600 12px system-ui!important;white-space:nowrap}",
    "#lgp-accessibility-panel{position:absolute;right:12px;top:calc(100% + 8px);z-index:10000;width:min(300px,calc(100vw - 24px));padding:14px;border:1px solid #d9e5e9;border-radius:16px;background:#fff;color:#123047;box-shadow:0 12px 36px #082f4926}",
    "#lgp-accessibility-panel[hidden]{display:none}",
    "#lgp-accessibility-panel p{margin:0 0 10px;font:500 13px/1.5 system-ui}",
    "#lgp-connectivity{display:block;margin-bottom:10px;font:700 12px system-ui;color:#176b4c}",
    "#lgp-connectivity.offline{color:#875a18}",
    ".lgp-accessibility-actions{display:flex;gap:8px;flex-wrap:wrap}",
    ".lgp-accessibility-actions button{border:1px solid #cbdde3;border-radius:10px;background:#082f49;color:#fff;padding:9px 12px;font:700 12px system-ui}",
    ".topbar-right{position:relative}"
  ].join("");
  document.head.appendChild(style);

  const topbar = document.querySelector(".topbar-right");
  if (!topbar) return;
  const root = document.createElement("div");
  root.id = "lgp-accessibility-tools";
  root.innerHTML =
    '<button class="button button-quiet lgp-accessibility-trigger" id="lgp-accessibility-toggle" type="button" aria-expanded="false" aria-controls="lgp-accessibility-panel">Aksè</button>' +
    '<section id="lgp-accessibility-panel" aria-label="Zouti aksè" hidden>' +
      '<p id="lgp-connectivity" role="status" aria-live="polite"></p>' +
      '<p>Opsyon pou ede w itilize LakayGoPay pi fasil.</p>' +
      '<div class="lgp-accessibility-actions">' +
        '<button id="lgp-speak" type="button">🔊 Li paj la</button>' +
        '<button id="lgp-stop" type="button">Sispann lekti</button>' +
      '</div>' +
    '</section>';
  topbar.appendChild(root);

  const toggle = root.querySelector("#lgp-accessibility-toggle");
  const panel = root.querySelector("#lgp-accessibility-panel");
  const status = root.querySelector("#lgp-connectivity");
  const speak = root.querySelector("#lgp-speak");
  const stop = root.querySelector("#lgp-stop");

  function setOpen(open) {
    panel.hidden = !open;
    toggle.setAttribute("aria-expanded", String(open));
  }
  function updateConnection() {
    const online = navigator.onLine;
    status.textContent = online ? "Koneksyon disponib" : "Ou offline — pa fè peman";
    status.classList.toggle("offline", !online);
  }

  toggle.addEventListener("click", function () {
    setOpen(panel.hidden);
  });
  document.addEventListener("click", function (event) {
    if (!root.contains(event.target)) setOpen(false);
  });
  document.addEventListener("keydown", function (event) {
    if (event.key === "Escape" && !panel.hidden) {
      setOpen(false);
      toggle.focus();
    }
  });
  window.addEventListener("online", updateConnection);
  window.addEventListener("offline", updateConnection);
  updateConnection();

  speak.addEventListener("click", function () {
    if (!( "speechSynthesis" in window) || !( "SpeechSynthesisUtterance" in window)) {
      status.textContent = "Lekti vokal pa sipòte sou navigatè sa a.";
      return;
    }
    window.speechSynthesis.cancel();
    const main = document.querySelector("main#appView:not([hidden])") ||
      document.querySelector("main#authView:not([hidden])") || document.querySelector("main");
    const text = (main ? main.innerText : document.body.innerText).replace(/\\s+/g, " ").trim().slice(0, 5000);
    if (!text) return;
    const utterance = new SpeechSynthesisUtterance(text);
    utterance.lang = "ht-HT";
    utterance.rate = 0.92;
    const voices = window.speechSynthesis.getVoices();
    const creole = voices.find(function (voice) { return /^ht([-_]|$)/i.test(voice.lang); });
    const french = voices.find(function (voice) { return /^fr([-_]|$)/i.test(voice.lang); });
    if (creole || french) {
      utterance.voice = creole || french;
      utterance.lang = (creole || french).lang || utterance.lang;
    }
    window.speechSynthesis.speak(utterance);
  });
  stop.addEventListener("click", function () {
    if ("speechSynthesis" in window) window.speechSynthesis.cancel();
  });
  window.addEventListener("pagehide", function () {
    if ("speechSynthesis" in window) window.speechSynthesis.cancel();
  });
})();