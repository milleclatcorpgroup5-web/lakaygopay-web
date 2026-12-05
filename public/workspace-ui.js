(() => {
  "use strict";
  const LANG_KEY = "lakaygopay_language";
  const translations = {
    ht: { language:"Lang", clientKicker:"ESPAS FINANSYE OU", home:"Akèy", send:"Voye", receive:"Resevwa", scan:"Eskane QR", history:"Aktivite", profile:"Pwofil", walletTitle:"Bous mwen yo", sendTitle:"Voye lajan", receiveTitle:"Resevwa lajan", scanTitle:"Peye ak QR", historyTitle:"Istwa tranzaksyon", profileTitle:"Pwofil ak sèvis", family:"Fanmi", familyTitle:"Wallet Fanmi", familyAction:"Wallet Fanmi", sendAction:"Voye lajan", receiveAction:"Rezève lajan", scanAction:"Eskane QR", historyAction:"Dènye tranzaksyon yo", viewAll:"Wè tout aktivite", merchantGreeting:"Bonjou, Machann!", merchantIntro:"Kwaze biznis ou, grandi pi lwen.", merchantHome:"Akèy", merchantAccept:"Aksepte peman", merchantHistory:"Tranzaksyon", merchantBack:"Retounen Espas Kliyan", adminTitle:"Administration", adminOverview:"Apèsi", adminOperations:"Operasyon", adminFinance:"Finans", adminSecurity:"Sekirite", adminTeam:"Ekip", merchantPinTitle:"Sekirite PIN machann", merchantPinCurrent:"PIN aktyèl 6 chif", merchantPinNew:"Nouvo PIN 6 chif", merchantPinConfirm:"Konfime nouvo PIN", merchantPinSave:"Chanje PIN", merchantPinHint:"Sèvi ak ansyen PIN ou pou mete yon nouvo. Pa pataje PIN ou.", merchantPinSuccess:"PIN machann ou chanje avèk siksè.", merchantPinError:"Nou pa kapab chanje PIN lan. Verifye enfòmasyon yo epi eseye ankò.", agentPinTitle:"Sekirite PIN ajan", agentPinSuccess:"PIN ajan ou chanje avèk siksè.", pinInvalid:"PIN aktyèl la pa kòrèk.", pinNotSet:"Ou poko mete PIN machann/ajan ou.", pinLocked:"PIN lan bloke tanporèman. Eseye pita.", pinWeak:"Nouvo PIN lan twò fasil pou devine.", pinMismatch:"De nouvo PIN yo pa menm.", pinSame:"Nouvo PIN lan dwe diferan.", pinConflict:"PIN lan chanje deja. Rekonekte epi eseye ankò.", pinRecoveryTitle:"Mwen bliye PIN mwen · Rekiperasyon", pinRecoveryHint:"Kòd sa a dwe soti nan Administrasyon apre yo fin verifye idantite ou. Li sèvi yon sèl fwa epi li ekspire apre 10 minit.", pinRecoveryCode:"Kòd rekiperasyon 64 karaktè", pinRecoveryNew:"Nouvo PIN 6 chif", pinRecoveryConfirm:"Konfime nouvo PIN", pinRecoverySubmit:"Rekipere PIN", pinRecoverySuccess:"PIN ou rekipere avèk siksè. Kenbe nouvo PIN lan prive.", pinRecoveryInvalid:"Kòd rekiperasyon an pa valab oswa li ekspire." },
    fr: { language:"Langue", clientKicker:"VOTRE ESPACE FINANCIER", home:"Accueil", send:"Envoyer", receive:"Recevoir", scan:"Scanner QR", history:"Activité", profile:"Profil", walletTitle:"Mes portefeuilles", sendTitle:"Envoyer de l'argent", receiveTitle:"Recevoir de l'argent", scanTitle:"Payer par QR", historyTitle:"Historique des transactions", profileTitle:"Profil et services", family:"Famille", familyTitle:"Portefeuille familial", familyAction:"Espace famille", sendAction:"Envoyer de l'argent", receiveAction:"Réserver des fonds", scanAction:"Scanner un QR", historyAction:"Dernières transactions", viewAll:"Voir toute l'activité", merchantGreeting:"Bonjour, commerçant !", merchantIntro:"Développez votre activité en toute simplicité.", merchantHome:"Accueil", merchantAccept:"Accepter un paiement", merchantHistory:"Transactions", merchantBack:"Retour à l'espace client", adminTitle:"Administration", adminOverview:"Vue d'ensemble", adminOperations:"Opérations", adminFinance:"Finances", adminSecurity:"Sécurité", adminTeam:"Équipe", merchantPinTitle:"Sécurité du PIN commerçant", merchantPinCurrent:"PIN actuel à 6 chiffres", merchantPinNew:"Nouveau PIN à 6 chiffres", merchantPinConfirm:"Confirmer le nouveau PIN", merchantPinSave:"Changer le PIN", merchantPinHint:"Utilisez votre ancien PIN pour en définir un nouveau. Ne partagez jamais votre PIN.", merchantPinSuccess:"Votre PIN commerçant a été changé.", merchantPinError:"Impossible de changer le PIN. Vérifiez les informations et réessayez.", agentPinTitle:"Sécurité du PIN agent", agentPinSuccess:"Votre PIN agent a été changé.", pinInvalid:"Le PIN actuel est incorrect.", pinNotSet:"Vous n’avez pas encore défini votre PIN commerçant/agent.", pinLocked:"Le PIN est temporairement verrouillé. Réessayez plus tard.", pinWeak:"Le nouveau PIN est trop facile à deviner.", pinMismatch:"Les deux nouveaux PIN ne correspondent pas.", pinSame:"Le nouveau PIN doit être différent.", pinConflict:"Le PIN a déjà changé. Reconnectez-vous puis réessayez.", pinRecoveryTitle:"PIN oublié · Récupération", pinRecoveryHint:"Ce code est émis par l’administration après vérification de votre identité. Il est utilisable une seule fois et expire après 10 minutes.", pinRecoveryCode:"Code de récupération (64 caractères)", pinRecoveryNew:"Nouveau PIN à 6 chiffres", pinRecoveryConfirm:"Confirmer le nouveau PIN", pinRecoverySubmit:"Récupérer le PIN", pinRecoverySuccess:"Votre PIN a été récupéré. Gardez votre nouveau PIN confidentiel.", pinRecoveryInvalid:"Le code de récupération est invalide ou expiré." },
    en: { language:"Language", clientKicker:"YOUR FINANCIAL SPACE", home:"Home", send:"Send", receive:"Receive", scan:"Scan QR", history:"Activity", profile:"Profile", walletTitle:"My wallets", sendTitle:"Send money", receiveTitle:"Receive money", scanTitle:"Pay with QR", historyTitle:"Transaction history", profileTitle:"Profile and services", family:"Family", familyTitle:"Family Wallet", familyAction:"Family Wallet", sendAction:"Send money", receiveAction:"Reserve funds", scanAction:"Scan QR", historyAction:"Recent transactions", viewAll:"View all activity", merchantGreeting:"Hello, Merchant!", merchantIntro:"Grow your business with simpler payments.", merchantHome:"Home", merchantAccept:"Accept payment", merchantHistory:"Transactions", merchantBack:"Back to Customer Space", adminTitle:"Administration", adminOverview:"Overview", adminOperations:"Operations", adminFinance:"Finance", adminSecurity:"Security", adminTeam:"Team", merchantPinTitle:"Merchant PIN security", merchantPinCurrent:"Current 6-digit PIN", merchantPinNew:"New 6-digit PIN", merchantPinConfirm:"Confirm new PIN", merchantPinSave:"Change PIN", merchantPinHint:"Use your current PIN to set a new one. Never share your PIN.", merchantPinSuccess:"Your merchant PIN was changed successfully.", merchantPinError:"Could not change the PIN. Check the details and try again.", agentPinTitle:"Agent PIN security", agentPinSuccess:"Your agent PIN was changed successfully.", pinInvalid:"The current PIN is incorrect.", pinNotSet:"You have not set a merchant/agent PIN yet.", pinLocked:"The PIN is temporarily locked. Try again later.", pinWeak:"The new PIN is too easy to guess.", pinMismatch:"The two new PINs do not match.", pinSame:"The new PIN must be different.", pinConflict:"The PIN has already changed. Sign in again and retry.", pinRecoveryTitle:"Forgot PIN · Recovery", pinRecoveryHint:"This code is issued by Administration after your identity is verified. It is single-use and expires after 10 minutes.", pinRecoveryCode:"64-character recovery code", pinRecoveryNew:"New 6-digit PIN", pinRecoveryConfirm:"Confirm new PIN", pinRecoverySubmit:"Recover PIN", pinRecoverySuccess:"Your PIN has been recovered. Keep the new PIN private.", pinRecoveryInvalid:"The recovery code is invalid or expired." }
  };
  let lang = "ht";
  try { const saved = localStorage.getItem(LANG_KEY); if (translations[saved]) lang = saved; } catch {}
  const $ = (s, r=document) => r.querySelector(s);
  const $$ = (s, r=document) => Array.from(r.querySelectorAll(s));
  const tr = (key) => translations[lang]?.[key] || translations.ht[key] || key;
  function applyTranslations(root=document) {
    $$("[data-lgp-i18n]", root).forEach(node => {
      const key = node.dataset.lgpI18n;
      if (translations[lang]?.[key]) node.textContent = tr(key);
    });
    document.documentElement.lang = lang;
  }
  async function submitPinRecoveryForm(form, noticeSelector) {
    const submit=form.querySelector('button[type="submit"]');
    const notice=$(noticeSelector,form);
    const values=Object.fromEntries(new FormData(form).entries());
    notice.textContent="";
    submit.disabled=true;
    try{
      const response=await fetch("/api/merchant/pin/recovery/complete",{method:"POST",headers:{"content-type":"application/json"},credentials:"same-origin",body:JSON.stringify(values)});
      const result=await response.json().catch(()=>({}));
      if(!response.ok)throw new Error(result.error||"PIN_RECOVERY_FAILED");
      form.reset();
      notice.textContent=tr("pinRecoverySuccess");
    }catch(error){
      const messages={
        MERCHANT_PIN_RECOVERY_CHALLENGE_INVALID:"pinRecoveryInvalid",
        MERCHANT_PIN_MUST_BE_6_DIGITS:"merchantPinError",
        MERCHANT_PIN_CONFIRMATION_MISMATCH:"pinMismatch",
        MERCHANT_PIN_TOO_WEAK:"pinWeak",
        MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE:"pinRecoveryInvalid"
      };
      notice.textContent=tr(messages[error.message]||"pinRecoveryInvalid");
    }finally{submit.disabled=false;}
  }
  function addLanguageControl() {
    const host = $(".topbar-right") || $(".top-actions");
    if (!host || $("#lgpLanguageControl")) return;
    const label = document.createElement("label");
    label.id = "lgpLanguageControl";
    label.className = "lgp-language-control";
    label.innerHTML = '<span data-lgp-i18n="language">Lang</span><select aria-label="Chwazi lang"><option value="ht">Kreyòl</option><option value="fr">Français</option><option value="en">English</option></select>';
    const select = $("select", label);
    select.value = lang;
    select.addEventListener("change", () => {
      lang = translations[select.value] ? select.value : "ht";
      try { localStorage.setItem(LANG_KEY, lang); } catch {}
      applyTranslations(document);
    });
    host.prepend(label);
    applyTranslations(label);
  }
  function navButton(key, icon, screen) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "lgp-nav-item";
    button.dataset.lgpScreen = screen;
    button.setAttribute("aria-current", screen === "home" ? "page" : "false");
    const glyph = document.createElement("span");
    glyph.className = "lgp-nav-icon";
    glyph.setAttribute("aria-hidden", "true");
    glyph.textContent = icon;
    const text = document.createElement("span");
    text.dataset.lgpI18n = key;
    text.textContent = tr(key);
    button.append(glyph, text);
    return button;
  }
  function makeScreen(id, titleKey) {
    const screen = document.createElement("section");
    screen.className = "lgp-screen";
    screen.dataset.lgpScreenPanel = id;
    screen.hidden = id !== "home";
    const heading = document.createElement("div");
    heading.className = "lgp-screen-heading";
    const title = document.createElement("h2");
    title.dataset.lgpI18n = titleKey;
    title.textContent = tr(titleKey);
    heading.append(title);
    screen.append(heading);
    return screen;
  }
  function activateScreen(workspace, screenId) {
    $$("[data-lgp-screen-panel]", workspace).forEach(panel => panel.hidden = panel.dataset.lgpScreenPanel !== screenId);
    $$("[data-lgp-screen]", workspace).forEach(button => {
      const active = button.dataset.lgpScreen === screenId;
      button.classList.toggle("active", active);
      button.setAttribute("aria-current", active ? "page" : "false");
    });
    window.scrollTo({ top:0, behavior:"smooth" });
  }
  function decorateClient() {
    const app = $("#appView"), workspace = $("#clientWorkspace");
    if (!app || !workspace || workspace.dataset.lgpReady === "1") return;
    workspace.dataset.lgpReady = "1";
    workspace.classList.add("lgp-client-workspace");
    const welcome = $(".welcome-row", app);
    if (welcome) {
      welcome.classList.add("lgp-client-welcome");
      const eyebrow = $(".eyebrow", welcome);
      if (eyebrow) eyebrow.dataset.lgpI18n = "clientKicker";
      workspace.prepend(welcome);
    }
    const oldNav = $(".app-quick-nav", workspace);
    const disclaimer = $(".app-footer", workspace);
    if (disclaimer) {
      disclaimer.classList.add("lgp-client-disclaimer");
      if (oldNav) oldNav.before(disclaimer);
      else if (welcome) welcome.after(disclaimer);
    }
    if (oldNav) oldNav.hidden = true;
    const definitions = [["home","walletTitle"],["send","sendTitle"],["receive","receiveTitle"],["scan","scanTitle"],["family","familyTitle"],["history","historyTitle"],["profile","profileTitle"]];
    const screens = new Map(definitions.map(([id,key]) => [id,makeScreen(id,key)]));
    const placements = {
      home:["walletSection"],
      send:["transferSection"],
      receive:["personalReceiveSection","personalReceiveLookupSection"],
      scan:["qrPaymentSection"],
      family:["familyWalletSection","familySendSection"],
      history:["activitySection"],
      profile:["profileSection","settingsPanel","cardProgramSection","exchangeQuoteSection","withdrawalSection","connectPayoutsSection","savingsSection","agentSection","partnerCenterSection"]
    };
    Object.entries(placements).forEach(([screenId,ids]) => ids.forEach(id => {
      const node = document.getElementById(id);
      if (node && workspace.contains(node)) screens.get(screenId).append(node);
    }));
    const agentCash = $("#agentCashWorkspace", app);
    if (agentCash) screens.get("profile").append(agentCash);
    const agentPinPanel=$("#agentPinPanel",app);
    if(agentPinPanel && !$("#agentPinChangeCard",agentPinPanel)){
      const agentPinCard=document.createElement("section");
      agentPinCard.id="agentPinChangeCard";
      agentPinCard.className="surface-card lgp-agent-pin-change-card";
      agentPinCard.hidden=true;
      agentPinCard.innerHTML='<div class="section-heading"><h3 data-lgp-i18n="agentPinTitle"></h3></div><p class="field-hint" data-lgp-i18n="merchantPinHint"></p><form id="agentPinChangeForm" class="profile-form"><label><span data-lgp-i18n="merchantPinCurrent"></span><input name="current_pin" type="password" inputmode="numeric" autocomplete="current-password" pattern="[0-9]{6}" maxlength="6" required></label><label><span data-lgp-i18n="merchantPinNew"></span><input name="new_pin" type="password" inputmode="numeric" autocomplete="new-password" pattern="[0-9]{6}" maxlength="6" required></label><label><span data-lgp-i18n="merchantPinConfirm"></span><input name="confirm_pin" type="password" inputmode="numeric" autocomplete="new-password" pattern="[0-9]{6}" maxlength="6" required></label><button class="button button-secondary" type="submit" data-lgp-i18n="merchantPinSave"></button><p class="field-hint" id="agentPinChangeNotice" role="status" aria-live="polite"></p></form><details class="pin-recovery-details"><summary data-lgp-i18n="pinRecoveryTitle"></summary><p class="field-hint" data-lgp-i18n="pinRecoveryHint"></p><form id="agentPinRecoveryForm" class="profile-form"><label><span data-lgp-i18n="pinRecoveryCode"></span><input name="recovery_code" type="password" inputmode="text" autocomplete="one-time-code" pattern="[a-fA-F0-9]{64}" maxlength="64" required></label><label><span data-lgp-i18n="pinRecoveryNew"></span><input name="new_pin" type="password" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" autocomplete="new-password" required></label><label><span data-lgp-i18n="pinRecoveryConfirm"></span><input name="confirm_pin" type="password" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" autocomplete="new-password" required></label><button class="button button-secondary" type="submit" data-lgp-i18n="pinRecoverySubmit"></button><p class="field-hint" id="agentPinRecoveryNotice" role="status" aria-live="polite"></p></form></details>';
      agentPinPanel.append(agentPinCard);
    }

    const actions = document.createElement("div");
    actions.className = "lgp-home-actions";
    [["sendAction","↗","send"],["receiveAction","↓","receive"],["scanAction","▦","scan"],["familyAction","⌂","family"],["historyAction","◷","history"]].forEach(([key,icon,id]) => {
      const button = document.createElement("button");
      button.type = "button";
      button.className = "lgp-action-tile";
      button.dataset.lgpGoScreen = id;
      const glyph = document.createElement("span");
      glyph.className = "lgp-action-icon";
      glyph.textContent = icon;
      const label = document.createElement("span");
      label.dataset.lgpI18n = key;
      label.textContent = tr(key);
      button.append(glyph,label);
      actions.append(button);
    });
    screens.get("home").append(actions);
    const allActivity = document.createElement("button");
    allActivity.type = "button";
    allActivity.className = "lgp-recent-link";
    allActivity.dataset.lgpGoScreen = "history";
    allActivity.dataset.lgpI18n = "viewAll";
    allActivity.textContent = tr("viewAll");
    screens.get("home").append(allActivity);

    const nav = document.createElement("nav");
    nav.className = "lgp-workspace-nav lgp-client-nav";
    nav.setAttribute("aria-label","Navigasyon Espas Kliyan");
    [["home","⌂","home"],["send","↗","send"],["receive","↓","receive"],["scan","▦","scan"],["family","♧","family"],["history","◷","history"],["profile","♙","profile"]].forEach(item => nav.append(navButton(...item)));
    const screenHost = document.createElement("div");
    screenHost.className = "lgp-screen-host";
    definitions.forEach(([id]) => screenHost.append(screens.get(id)));
    if (oldNav) {
      oldNav.before(nav);
      nav.after(screenHost);
    } else {
      const anchor = disclaimer || welcome;
      if (anchor) {
        anchor.after(nav,screenHost);
      } else {
        workspace.append(nav,screenHost);
      }
    }
    const accountShortcut = document.createElement("button");
    accountShortcut.type = "button";
    accountShortcut.className = "lgp-account-fab";
    accountShortcut.dataset.lgpGoScreen = "profile";
    accountShortcut.setAttribute("aria-label","Louvri pwofil ak kont LakayGoPay");
    accountShortcut.textContent = "Konekte / Kont LakayGoPay";
    workspace.append(accountShortcut);
    workspace.addEventListener("click",event => {
      const action = event.target.closest("[data-lgp-go-screen]");
      const tab = event.target.closest("[data-lgp-screen]");
      if (action) activateScreen(workspace,action.dataset.lgpGoScreen);
      else if (tab) activateScreen(workspace,tab.dataset.lgpScreen);
    });
    workspace.addEventListener("submit",async event=>{
      const recoveryForm=event.target.closest("#agentPinRecoveryForm");
      if(recoveryForm){event.preventDefault();await submitPinRecoveryForm(recoveryForm,"#agentPinRecoveryNotice");return;}
      const form=event.target.closest("#agentPinChangeForm");
      if(!form)return;
      event.preventDefault();
      const submit=form.querySelector('button[type="submit"]');
      const notice=$("#agentPinChangeNotice",form);
      const values=Object.fromEntries(new FormData(form).entries());
      notice.textContent="";
      submit.disabled=true;
      try{
        const response=await fetch("/api/merchant/pin/change",{method:"POST",headers:{"content-type":"application/json"},credentials:"same-origin",body:JSON.stringify(values)});
        const result=await response.json().catch(()=>({}));
        if(!response.ok)throw new Error(result.error||"PIN_CHANGE_FAILED");
        form.reset();
        notice.textContent=tr("agentPinSuccess");
      }catch(error){
        const messages={
          MERCHANT_PIN_INVALID:"pinInvalid",
          MERCHANT_PIN_NOT_SET:"pinNotSet",
          MERCHANT_PIN_TEMPORARILY_LOCKED:"pinLocked",
          MERCHANT_PIN_TOO_WEAK:"pinWeak",
          MERCHANT_PIN_CONFIRMATION_MISMATCH:"pinMismatch",
          MERCHANT_PIN_MUST_DIFFER_FROM_CURRENT:"pinSame",
          MERCHANT_PIN_CHANGE_CONFLICT:"pinConflict"
        };
        notice.textContent=tr(messages[error.message]||"merchantPinError");
      }finally{submit.disabled=false;}
    });
    const headings = [["#walletSection .section-heading h2","walletTitle"],["#transferSection h2","sendTitle"],["#personalReceiveSection h2","receiveTitle"],["#qrPaymentSection h2","scanTitle"],["#familyWalletSection h2","familyTitle"],["#activitySection h2","historyTitle"],["#profileSection h2","profileTitle"]];
    headings.forEach(([selector,key]) => { const el=$(selector,workspace); if(el) el.dataset.lgpI18n=key; });
    document.body.classList.add("lgp-client-redesigned");
    applyTranslations(workspace);
    if(agentPinPanel) fetch("/api/merchant/pin/status",{credentials:"same-origin"}).then(r=>r.ok?r.json():Promise.reject(new Error("status unavailable"))).then(data=>{const card=$("#agentPinChangeCard",agentPinPanel);if(card)card.hidden=!data.pin_configured;}).catch(()=>{const card=$("#agentPinChangeCard",agentPinPanel);if(card)card.hidden=true;});
  }
  function decorateMerchant() {
    const workspace = $("#merchantWorkspace"), section=$("#merchantSection");
    if (!workspace || !section || workspace.dataset.lgpReady === "1") return;
    workspace.dataset.lgpReady = "1";
    workspace.classList.add("lgp-merchant-workspace");
    section.classList.add("lgp-merchant-root");
    const intro = $(".merchant-workspace-heading",workspace);
    if (intro) {
      const h = $("h2",intro), p=$(".muted",intro), back=$("#clientQuickLink",intro);
      if(h){h.dataset.lgpI18n="merchantGreeting";h.textContent=tr("merchantGreeting");}
      if(p){p.dataset.lgpI18n="merchantIntro";p.textContent=tr("merchantIntro");}
      if(back){back.dataset.lgpI18n="merchantBack";back.textContent=tr("merchantBack");}
    }
    const firstHeading=$(".section-heading",section), details=$("#merchantDetails"), pinSetup=$("#merchantPinPanel"), qr=$("#merchantQrPanel");
    const oldHistoryTitle=$(".merchant-history-title",qr || section), oldList=$("#merchantPaymentsList",qr || section);
    const overview=document.createElement("section");
    overview.className="lgp-merchant-screen";overview.dataset.lgpMerchantPanel="overview";
    if(firstHeading) overview.append(firstHeading);
    if(details) overview.append(details);
    if(pinSetup) overview.append(pinSetup);
    const quick=document.createElement("div");quick.className="lgp-merchant-quick-actions";
    [["merchantAccept","▦","accept"],["merchantHistory","◷","history"]].forEach(([key,icon,id])=>{
      const b=document.createElement("button");b.type="button";b.className="lgp-action-tile";b.dataset.lgpMerchantGo=id;
      const g=document.createElement("span");g.className="lgp-action-icon";g.textContent=icon;
      const l=document.createElement("span");l.dataset.lgpI18n=key;l.textContent=tr(key);b.append(g,l);quick.append(b);
    });
    overview.append(quick);
    const pinCard=document.createElement("section");
    pinCard.className="surface-card lgp-merchant-pin-card";
    pinCard.innerHTML='<div class="section-heading"><h2 data-lgp-i18n="merchantPinTitle"></h2></div><p class="field-hint" data-lgp-i18n="merchantPinHint"></p><form id="merchantPinChangeForm" class="profile-form"><label><span data-lgp-i18n="merchantPinCurrent"></span><input name="current_pin" type="password" inputmode="numeric" autocomplete="current-password" pattern="[0-9]{6}" maxlength="6" required></label><label><span data-lgp-i18n="merchantPinNew"></span><input name="new_pin" type="password" inputmode="numeric" autocomplete="new-password" pattern="[0-9]{6}" maxlength="6" required></label><label><span data-lgp-i18n="merchantPinConfirm"></span><input name="confirm_pin" type="password" inputmode="numeric" autocomplete="new-password" pattern="[0-9]{6}" maxlength="6" required></label><button class="button button-secondary" type="submit" data-lgp-i18n="merchantPinSave"></button><p class="field-hint" id="merchantPinChangeNotice" role="status" aria-live="polite"></p></form><details class="pin-recovery-details"><summary data-lgp-i18n="pinRecoveryTitle"></summary><p class="field-hint" data-lgp-i18n="pinRecoveryHint"></p><form id="merchantPinRecoveryForm" class="profile-form"><label><span data-lgp-i18n="pinRecoveryCode"></span><input name="recovery_code" type="password" inputmode="text" autocomplete="one-time-code" pattern="[a-fA-F0-9]{64}" maxlength="64" required></label><label><span data-lgp-i18n="pinRecoveryNew"></span><input name="new_pin" type="password" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" autocomplete="new-password" required></label><label><span data-lgp-i18n="pinRecoveryConfirm"></span><input name="confirm_pin" type="password" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" autocomplete="new-password" required></label><button class="button button-secondary" type="submit" data-lgp-i18n="pinRecoverySubmit"></button><p class="field-hint" id="merchantPinRecoveryNotice" role="status" aria-live="polite"></p></form></details>';
    pinCard.id="merchantPinChangeCard";
    pinCard.hidden=true;
    overview.append(pinCard);
    const accept=document.createElement("section");accept.className="lgp-merchant-screen";accept.dataset.lgpMerchantPanel="accept";accept.hidden=true;
    if(qr){qr.classList.add("lgp-merchant-qr-card");if(oldHistoryTitle)oldHistoryTitle.remove();if(oldList)oldList.remove();accept.append(qr);}
    const history=document.createElement("section");history.className="lgp-merchant-screen";history.dataset.lgpMerchantPanel="history";history.hidden=true;
    const head=document.createElement("h2");head.dataset.lgpI18n="merchantHistory";head.textContent=tr("merchantHistory");history.append(head);
    if(oldHistoryTitle)oldHistoryTitle.remove();if(oldList)history.append(oldList);
    section.replaceChildren(overview,accept,history);
    const nav=document.createElement("nav");nav.className="lgp-workspace-nav lgp-merchant-nav";nav.setAttribute("aria-label","Navigasyon Espas Machann");
    [["merchantHome","⌂","overview"],["merchantAccept","▦","accept"],["merchantHistory","◷","history"]].forEach(([key,icon,id],index)=>{
      const b=document.createElement("button");b.type="button";b.className="lgp-nav-item"+(index===0?" active":"");b.dataset.lgpMerchantScreen=id;b.setAttribute("aria-current",index===0?"page":"false");
      const g=document.createElement("span");g.className="lgp-nav-icon";g.textContent=icon;
      const l=document.createElement("span");l.dataset.lgpI18n=key;l.textContent=tr(key);b.append(g,l);nav.append(b);
    });
    workspace.insertBefore(nav,section);
    workspace.addEventListener("submit",async event=>{
      const recoveryForm=event.target.closest("#merchantPinRecoveryForm,#agentPinRecoveryForm");
      if(recoveryForm){
        event.preventDefault();
        const noticeSelector=recoveryForm.id==="agentPinRecoveryForm"?"#agentPinRecoveryNotice":"#merchantPinRecoveryNotice";
        await submitPinRecoveryForm(recoveryForm,noticeSelector);
        return;
      }
      const form=event.target.closest("#merchantPinChangeForm,#agentPinChangeForm");
      if(!form)return;
      event.preventDefault();
      const submit=form.querySelector('button[type="submit"]');
      const noticeSelector=form.id==="agentPinChangeForm"?"#agentPinChangeNotice":"#merchantPinChangeNotice";
      const notice=$(noticeSelector,form);
      const values=Object.fromEntries(new FormData(form).entries());
      notice.textContent="";
      submit.disabled=true;
      try{
        const response=await fetch("/api/merchant/pin/change",{method:"POST",headers:{"content-type":"application/json"},credentials:"same-origin",body:JSON.stringify(values)});
        const result=await response.json().catch(()=>({}));
        if(!response.ok)throw new Error(result.error||"PIN_CHANGE_FAILED");
        form.reset();
        notice.textContent=form.id==="agentPinChangeForm"?tr("agentPinSuccess"):tr("merchantPinSuccess");
      }catch(error){
        const messages={
          MERCHANT_PIN_INVALID:"pinInvalid",
          MERCHANT_PIN_NOT_SET:"pinNotSet",
          MERCHANT_PIN_TEMPORARILY_LOCKED:"pinLocked",
          MERCHANT_PIN_TOO_WEAK:"pinWeak",
          MERCHANT_PIN_CONFIRMATION_MISMATCH:"pinMismatch",
          MERCHANT_PIN_MUST_DIFFER_FROM_CURRENT:"pinSame",
          MERCHANT_PIN_CHANGE_CONFLICT:"pinConflict"
        };
        notice.textContent=tr(messages[error.message]||"merchantPinError");
      }finally{submit.disabled=false;}
    });
    workspace.addEventListener("click",event=>{
      const trigger=event.target.closest("[data-lgp-merchant-screen],[data-lgp-merchant-go]");
      if(!trigger)return;
      const target=trigger.dataset.lgpMerchantScreen || trigger.dataset.lgpMerchantGo;
      $$("[data-lgp-merchant-panel]",section).forEach(panel=>panel.hidden=panel.dataset.lgpMerchantPanel!==target);
      $$("[data-lgp-merchant-screen]",workspace).forEach(b=>{const active=b.dataset.lgpMerchantScreen===target;b.classList.toggle("active",active);b.setAttribute("aria-current",active?"page":"false");});
      window.scrollTo({top:0,behavior:"smooth"});
    });
    applyTranslations(workspace);
    fetch("/api/merchant/pin/status",{credentials:"same-origin"}).then(r=>r.ok?r.json():Promise.reject(new Error("status unavailable"))).then(data=>{const card=$("#merchantPinChangeCard",workspace);if(card)card.hidden=!data.pin_configured;}).catch(()=>{const card=$("#merchantPinChangeCard",workspace);if(card)card.hidden=true;});
  }
  function decorateAdmin() {
    const view=$("#adminView"), nav=$(".admin-quick-nav",view);
    if(!view || !nav || view.dataset.lgpReady==="1") return;
    view.dataset.lgpReady="1";
    const shell=document.createElement("div");shell.className="lgp-admin-shell";
    const sidebar=document.createElement("aside");sidebar.className="lgp-admin-sidebar";
    sidebar.innerHTML='<div class="lgp-admin-side-brand"><span class="lgp-admin-shield">✓</span><span><strong>LakayGoPay</strong><small data-lgp-i18n="adminTitle">Administration</small></span></div>';
    const caption=document.createElement("p");caption.className="lgp-admin-side-caption";caption.textContent="MENI ADMINISTRASYON";
    const main=document.createElement("div");main.className="lgp-admin-main";
    const keys=["adminOverview","adminOperations","adminFinance","adminSecurity","adminTeam"];
    $$("a",nav).forEach((link,index)=>{if(keys[index])link.dataset.lgpI18n=keys[index];});
    nav.classList.add("lgp-admin-nav");
    sidebar.append(caption,nav);
    Array.from(view.children).filter(child=>child!==shell).forEach(child=>main.append(child));
    shell.append(sidebar,main);view.append(shell);
    $$(".admin-workspace-group > summary",main).forEach((summary,index)=>{if(keys[index])summary.dataset.lgpI18n=keys[index];});
    document.body.classList.add("lgp-admin-redesigned");
    applyTranslations(shell);
  }
  function init() {
    addLanguageControl();
    decorateClient();
    decorateMerchant();
    decorateAdmin();
    const observer=new MutationObserver(()=>{
      if(!$("#clientWorkspace")?.dataset.lgpReady)decorateClient();
      if(!$("#merchantWorkspace")?.dataset.lgpReady)decorateMerchant();
      if($("#adminView") && !$("#adminView").dataset.lgpReady)decorateAdmin();
    });
    observer.observe(document.body,{childList:true,subtree:true});
  }
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else init();
})();