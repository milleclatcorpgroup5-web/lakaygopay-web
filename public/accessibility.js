(function () {
  "use strict";
  if (document.getElementById("lgp-accessibility-tools")) return;
  const style = document.createElement("style");
  style.textContent = "#lgp-accessibility-tools{position:fixed;right:14px;bottom:14px;z-index:9999;display:flex;gap:8px;align-items:center;flex-wrap:wrap;justify-content:flex-end;max-width:calc(100vw - 28px)}#lgp-accessibility-tools button{border:1px solid #cbdde3;border-radius:999px;background:#082f49;color:#fff;padding:10px 13px;font:700 12px system-ui;box-shadow:0 4px 18px #082f4930}#lgp-connectivity{font:700 11px system-ui;padding:8px 10px;border-radius:999px;background:#e8f5ef;color:#176b4c}#lgp-connectivity.offline{background:#fff1df;color:#875a18}";
  document.head.appendChild(style);
  const root = document.createElement("div");
  root.id = "lgp-accessibility-tools";
  root.innerHTML = '<span id="lgp-connectivity" role="status" aria-live="polite"></span><button id="lgp-speak" type="button" aria-label="Li kontni paj la byen fò">🔊 Li paj la</button><button id="lgp-stop" type="button" aria-label="Sispann lekti vokal">Sispann</button>';
  document.body.appendChild(root);
  const status = root.querySelector("#lgp-connectivity");
  const speak = root.querySelector("#lgp-speak");
  const stop = root.querySelector("#lgp-stop");
  function updateConnection() {
    const online = navigator.onLine;
    status.textContent = online ? "Koneksyon disponib" : "Ou offline — pa fè peman";
    status.classList.toggle("offline", !online);
  }
  window.addEventListener("online", updateConnection);
  window.addEventListener("offline", updateConnection);
  updateConnection();
  speak.addEventListener("click", function () {
    if (!("speechSynthesis" in window) || !("SpeechSynthesisUtterance" in window)) {
      status.textContent = "Lekti vokal pa sipòte sou navigatè sa a.";
      return;
    }
    window.speechSynthesis.cancel();
    const main = document.querySelector("main#appView:not([hidden])") ||
      document.querySelector("main#authView:not([hidden])") || document.querySelector("main");
    const text = (main ? main.innerText : document.body.innerText).replace(/\s+/g, " ").trim().slice(0, 5000);
    if (!text) return;
    const utterance = new SpeechSynthesisUtterance(text);
    utterance.lang = "ht-HT";
    utterance.rate = 0.92;
    const voices = window.speechSynthesis.getVoices();
    const creole = voices.find(function (voice) { return /^ht([-_]|$)/i.test(voice.lang); });
    const french = voices.find(function (voice) { return /^fr([-_]|$)/i.test(voice.lang); });
    if (creole || french) {\n      utterance.voice = creole || french;\n      utterance.lang = (creole || french).lang || utterance.lang;\n    }
    window.speechSynthesis.speak(utterance);
  });
  stop.addEventListener("click", function () {
    if ("speechSynthesis" in window) window.speechSynthesis.cancel();
  });
  window.addEventListener("pagehide", function () {
    if ("speechSynthesis" in window) window.speechSynthesis.cancel();
  });
})();