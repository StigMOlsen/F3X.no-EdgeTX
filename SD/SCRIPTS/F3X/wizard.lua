-- Oppsettveiviseren: startside (skisse A), steg 0 flykonfig, steg 1 servoretning,
-- steg 2 senter og steg 3 endepunkter. Steg 4, ESC, 6 og 7 ligger i adjust.lua,
-- steg 5 (skriv oppsett) i setup.lua.
-- Fremdrift, flykonfig og alle justerte verdier lagres per modell i
-- /SCRIPTS/F3X/DATA/f_<modellfil>.lua (eldre: m_<modellnavn>.lua).

return function(L, STD, P)
  local W = {}
  local V = STD.values
  local st = { done = {} }

  -- Hører fremdriften til denne modellen? Steg 0 setter alltid navn på kanalene, så en modell uten
  -- navn på noen av dem er ny: den har bare fått filnavnet (eller navnet) til en slettet modell.
  -- EdgeTX legger standardmikser i nye modeller, så «ingen mikser» er ikke nok.
  local function otherModel(t)
    if not t.cfg then return false end
    P.applyChannels(t.ch or P.channelsFromSig(t.chSig, t.auxCh))
    for _, c in ipairs(W.channels(t.cfg, true)) do
      local ok, o = pcall(model.getOutput, c.ch - 1)
      if not ok or not o or (o.name or "") ~= "" then return false end
    end
    return true
  end

  local function loadState()
    local key, nameKey = L.modelKey(), L.modelNameKey()
    st = L.load(key)
    if st and otherModel(st) then
      L.save("old_" .. key, st)   -- legges til side, ingenting slettes
      st = {}
      L.toast("Ny modell: veiviseren starter på nytt")
    elseif not st and key ~= nameKey then
      st = L.load(nameKey)   -- eldre fremdrift etter navn, eller kopi med samme navn
      if st and otherModel(st) then st = nil end
      if st then L.save(key, st) end
    end
    st = st or {}
    -- Et filnavn kan brukes på nytt etter sletting: blank modell = start på nytt
    if st.done and st.done.mix and L.modelEmpty() then st = {} end
    st.done = st.done or {}
    if st.cfg and (st.cfg.wing or 0) > 4 then st.cfg.wing = 4 end   -- tip-servoer er tatt ut
    -- Kanalene er låst til modellen, likt for alle pilotene
    if not st.ch then
      st.ch = P.channelsFromSig(st.chSig, st.auxCh)
      local old = st.chSig ~= nil
      st.chSig = nil
      if old then L.save(key, st) end
    end
    P.applyChannels(st.ch)
  end

  local function saveState()
    if not L.save(L.modelKey(), st) then L.toast("Kunne ikke lagre fremdrift", true) end
  end

  local function loadProfile()
    local p = P.load()
    if p then P.complete(p) end
    return p
  end

  -- Brukes av setup.lua og adjust.lua (W.S og W.A settes av verktøyet)
  function W.state() return st end
  function W.load() loadState() end
  function W.saveState() saveState() end
  function W.profile() return loadProfile() end

  -- Kanalene i bruk for en flykonfig, i rekkefølgen fra std.lua
  function W.channels(cfg, withMotor)
    local list = {}
    for _, r in ipairs(STD.order) do
      local use = (r == "ailL" or r == "ailR")
        or ((r == "flapL" or r == "flapR") and cfg.wing >= 4)
        or ((r == "tipL" or r == "tipR") and cfg.wing >= 6)
        or (r == "elev" and cfg.tail == "X")
        or (r == "rud" and (cfg.tail == "X" or cfg.tail == "M"))
        or ((r == "elevL" or r == "elevR") and cfg.tail == "M")
        or (r == "rud" and cfg.tail == "W" and cfg.rud == 1)
        or ((r == "rudL" or r == "rudR") and cfg.tail == "W" and cfg.rud == 2)
        or ((r == "vL" or r == "vR") and cfg.tail == "V")
      if use and STD.ch[r] then list[#list + 1] = { role = r, ch = STD.ch[r],
        name = (cfg.tail == "W" and STD.wingNames[r]) or STD.names[r] } end
    end
    if withMotor and cfg.motor then
      list[#list + 1] = { role = "motor", ch = STD.ch.motor, name = STD.names.motor }
    end
    return list
  end

  local function byChannel(list)
    local r = {}
    for i, c in ipairs(list) do r[i] = c end
    L.sort(r, function(a, b) return a.ch < b.ch end)
    return r
  end

  local function yesno(v) return v and "Ja" or "Nei" end

  local MAXSRC
  local function maxSource()
    if not MAXSRC then MAXSRC = L.findSource({ "max", "MAX" }) end
    return MAXSRC
  end

  local chSrcCache = {}
  local function chSource(ch)
    if chSrcCache[ch] == nil then chSrcCache[ch] = L.findSource({ "ch" .. ch, "CH" .. ch }) or false end
    return chSrcCache[ch] or nil
  end

  -- Utslaget fra mikseren, -1..1 (-1 = 100 % ned etter konvensjonen). getValue på en
  -- kanal gir mikserverdien før endepunkter, subtrim og reversering (sett på radioen).
  function W.outV(ch)
    local id = chSource(ch)
    if not id then return 0 end
    return (getValue(id) or 0) / 1024
  end

  -- Flap: -1 ved min-limit (mekanisk stopp, ca. 90 grader ned), 0 ved subtrim (i flukt),
  -- +1 ved max-limit. EdgeTX skalerer mikserverdien fra subtrim til limit, så det er
  -- mikserverdien direkte.
  function W.flapV(ch)
    return L.clamp(W.outV(ch), -1, 1)
  end

  ----------------------------------------------------------------------
  -- Flyfiguren i venstre del av skjermen (kap. 7b). o = { color = {role = farge},
  -- active = role, x, y, w, caption }. Gir trykkflatene til W.planeHits.
  function W.plane(cfg, o)
    o = o or {}
    local G = W.G
    local chmap = {}
    for _, c in ipairs(W.channels(cfg, true)) do chmap[c.role] = c.ch end
    local x, y, w = o.x or 12, o.y or 64, o.w or 390
    local hits = G.plane(cfg, x, y, w, { color = o.color, ch = chmap, active = o.active })
    if o.caption ~= false then
      L.text(x + math.floor(w / 2), y + math.floor(w * 0.70) + 6,
        o.caption or (cfg.tail == "W" and ("Flyvende vinge - " .. (cfg.rud or 0) .. " sideror" ..
          (cfg.motor and " - motor" or "")))
          or ((cfg.tail == "V" and "V-hale" or cfg.tail == "M" and "M-hale" or "Kryss-hale") .. " - " .. cfg.wing .. " vingeservoer" ..
          (cfg.motor and " - motor" or "")), SMLSIZE + CENTER, L.C.dim)
    end
    return hits
  end

  -- Usynlige knapper over rorene på flyfiguren. Legges til ETTER knapperaden,
  -- slik at fokusnummeret til knappene ikke endres. fn(role)
  function W.planeHits(list, hits, fn)
    for _, h in ipairs(hits or {}) do
      L.btn(list, h.x, h.y, h.w, h.h, "#" .. h.role, function() fn(h.role) end, { hidden = true })
    end
  end

  -- Farger per rolle: ferdig = grønn, aktiv = oransje, resten grå
  function W.roleColors(chs, isDone, activeRole)
    local col = {}
    for k, c in ipairs(chs) do
      if c.role == activeRole then col[c.role] = W.G.C.act
      elseif isDone(k, c) then col[c.role] = W.G.C.ok end
    end
    return col
  end

  local function outPct(ch)
    local id = chSource(ch)
    if not id then return nil end
    return L.round((getValue(id) or 0) / 10.24)
  end

  local function lr(role)   -- negativ retning for rollen, etter konvensjonen
    if role == "rud" or role == "rudL" or role == "rudR" then return "HØYRE", "VENSTRE" end
    return "NED", "OPP"
  end

  ----------------------------------------------------------------------
  -- Skisse A: startside

  -- Når steg 5 er kjørt én gang, skrives oppsettet på nytt automatisk etter hvert steg.
  -- Første gang må steg 5 kjøres for hånd (den varsler om at mikser overskrives).
  -- Flysperre (motorbryteren har vært på, flyet kan være i lufta): ingen skriving av hele
  -- oppsettet og ingen skjermer som tar rorene med testmikser
  function W.locked() return L.flyLocked(STD.ls.flyLock) end
  L.lockCheck = W.locked

  -- SIKKERHETSREGEL (Stig 2026-12-20): en modell som er satt opp, endres aldri av seg selv.
  -- Ny skriptversjon eller endret/byttet pilotoppsett skriver IKKE modellen. Den flyr som før, og
  -- stegene er sperret til brukeren selv velger 5 Skriv oppsett.

  -- Pilotoppsettet modellen er skrevet med. Navnet og (gamle) kanaler i profilen teller ikke.
  function W.profSig(prof)
    if not prof then return nil end
    local p = L.copy(prof)
    p.name, p.ch = nil, nil
    return L.ser(p)
  end

  -- Kalles av S.write når oppsettet er skrevet
  function W.markWritten()
    st.planVer, st.pending = STD.planVersion, nil
    st.profSig = W.profSig(loadProfile())
  end

  -- nil = modellen er skrevet med denne versjonen og dette pilotoppsettet.
  -- Ellers "broken" (et avbrutt steg, mikser kan mangle), "version" eller "pilot".
  function W.stale()
    if not st.done.mix then return nil end
    if st.planVer == nil then return "broken" end
    local why
    if st.planVer ~= STD.planVersion then why = "version"
    else
      local old = st.profSig and string.gsub(st.profSig, '%["ch"%]=%b{},?', "")
      if not old or old ~= W.profSig(loadProfile()) then why = "pilot" end
    end
    return why and st.pending and "broken" or why
  end

  -- Skriver bare videre på en modell som allerede er skrevet med samme versjon og pilotoppsett
  function W.autoWrite()
    local prof = loadProfile()
    if not (st.done.mix and st.cfg and prof and W.S) then return end
    if W.stale() then L.toast("Modellen er ikke endret. Kjør 5 for å skrive den.", true); return end
    if W.locked() then st.pending = true; saveState(); return end   -- skrives etter landing
    local _, bad = W.S.write(W.S.plan(st.cfg, prof, st), st)
    saveState()
    if bad == 0 then L.toast("Oppsettet er skrevet")
    else L.toast("Feil ved skriving - kjør steg 5", true) end
  end

  -- Fullfører bare det brukeren selv har satt i gang: et steg som ble avbrutt (radioen slått av
  -- mens veiviserens mikser var tatt ut), eller en endring som ventet på landing.
  function W.resumePending()
    if st.pending and not W.stale() and not W.locked() then W.autoWrite() end
  end

  function W.startScreen()
    local s = {}

    local function refresh()
      loadState()
      s.prof = loadProfile()
      W.resumePending()
      s.stale = W.stale()
    end

    -- Pilotoppsettet ligger i F3X.no-menyen. Mangler profilen, åpnes det her først.
    function s:enter()
      refresh()
      if not s.prof then L.push(P.entryScreen(nil)) end
    end
    function s:resume()
      refresh()
      -- Skriv bare når steget faktisk endret noe (Avbryt rører ikke modellen)
      if s.before and s.before ~= L.ser(st) then W.autoWrite() end
      s.before = nil
    end

    function s:draw(list)
      local info = model.getInfo()
      L.header("Oppsettveiviser", info and info.name or "")
      local cfg = st.cfg
      local ready = cfg ~= nil and s.prof ~= nil
      local motor = cfg and cfg.motor
      local hasTest = s.prof and s.prof.test and s.prof.test.ctrl ~= nil   -- pilot laget fra grunnen av
      local d = st.done
      local lock = W.locked()
      -- Alle stegene unntatt 6 er farlige i lufta: sperret, og lukkes hvis sperren slår inn
      local function push(f, safe) return function() local x = f(); x.danger = not safe; L.push(x) end end
      -- Steg som endrer oppsettet: skriv automatisk når du kommer tilbake hit
      local function pushW(f) return function() s.before = L.ser(st); local x = f(); x.danger = true; L.push(x) end end
      local old = s.stale   -- modellen er ikke skrevet med dette: bare 5 og 8 er åpne
      local rows = {
        { "0   Modell Config", cfg and "" or "ikke satt", pushW(W.configScreen), s.prof ~= nil },
        { "1   Servoretning", d.dir and "ferdig" or "-", pushW(W.dirScreen), ready and hasTest },
        { "2   Senter (PPM-senter)", d.center and "ferdig" or "-", pushW(W.centerScreen), ready and d.dir },
        { "3   Endepunkter", d.limits and "ferdig" or "-", pushW(W.limitScreen), ready and d.center },
        { "4   Utslag / rates", d.rates and "ferdig" or (d.limits and "-" or "gjør 3 først"), push(W.A.ratesScreen),
          ready },
        { "E   ESC-kalibrering", motor and (d.esc and "ferdig" or "-") or "ingen motor", pushW(W.A.escScreen),
          ready and motor },
        { "5   Skriv oppsett", d.mix and "skrevet" or "-", push(W.S.writeScreen), ready },
        { "6   Justering", d.mix and "" or "etter 5", push(W.A.menuScreen, true), ready and d.mix, true },
        { "7   Failsafe", (st.check and st.check.failsafe) and "testet" or "-", push(W.A.failsafeScreen), ready and d.mix },
        { "8   Sjekkliste", ready and (W.A.checkDone(st) .. " / " .. #W.A.CHECKS) or "", push(W.A.checkScreen), ready },
      }
      local colW = math.floor((L.W - 50) / 2)
      for i, r in ipairs(rows) do
        local col, row = (i <= 5) and 0 or 1, (i - 1) % 5
        if old and i ~= 7 and i ~= 10 then r[4] = false end
        L.btn(list, 20 + col * (colW + 10), 60 + row * 54, colW, 46, r[1], r[4] and (r[5] or not lock) and r[3] or nil,
          { left = true, right = r[2], icon = true })
      end
      -- Slik justeres verdiene (steg 2, 3, 4 og meny 6)
      if lock then
        L.text(20, 366, L.LOCK_TEXT, SMLSIZE, L.C.warn)
        L.text(20, 388, "Bare 6 Justering er åpen (det som er trygt i lufta).", SMLSIZE, L.C.dim)
      elseif old == "broken" then
        L.text(20, 366, "Kjør 5 Skriv oppsett før du flyr.", SMLSIZE, L.C.warn)
      elseif old then
        L.text(20, 366, "Modellen er IKKE endret og virker som før. Vil du ta i bruk det nye,", SMLSIZE, L.C.text)
        L.text(20, 388, "kjør 5: da skrives hele modellen på nytt. Sjekk alle rorene etterpå.", SMLSIZE, L.C.text)
      elseif s.prof then
        L.text(20, 366, "Justering: S1 = grov, S2 = fin justering. Sett begge i midten før hvert ror.",
          SMLSIZE, L.C.text)
        L.text(20, 388, "PAGE>/< eller knapp 1-6 hopper uten å lagre. Bare Lagre/Bekreft lagrer.", SMLSIZE, L.C.dim)
      end
      if not s.prof then
        L.text(20, 340, "Lagre pilotoppsettet først (F3X.no -> Pilotoppsett).", SMLSIZE, L.C.dim)
      elseif old then
        L.text(20, 340, old == "broken" and "Et steg ble avbrutt. Mikser kan mangle i modellen!"
          or old == "version" and "Modellen er skrevet med en annen versjon av F3X.no."
          or "Modellen er skrevet med et annet pilotoppsett enn det som er valgt nå.", SMLSIZE, L.C.warn)
      elseif not cfg then
        L.text(20, 340, "Sett flykonfigurasjonen (0) før de andre stegene.", SMLSIZE, L.C.dim)
      elseif not hasTest then
        L.text(20, 340, "Velg Lære-/testbryter i F3X.no -> Pilotoppsett. Steg 1 trenger den.", SMLSIZE, L.C.warn)
      elseif not d.mix then
        L.text(20, 340, "Kjør 1-4 og skriv oppsettet (5). Juster deretter i 6.", SMLSIZE, L.C.dim)
      else
        L.text(20, 340, "Endret noe i 0 eller 4? Skriv oppsettet (5) på nytt.", SMLSIZE, L.C.dim)
      end
      L.btn(list, 20, 418, 220, 54, "Avslutt", function() L.quit() end)
      if not s.focusSet then
        s.focusSet = true
        s.focus = 1
        for i, r in ipairs(rows) do
          if r[4] and (r[2] == "-" or r[2] == "ikke satt") then s.focus = i; break end
        end
      end
    end

    return s
  end

  ----------------------------------------------------------------------
  -- Steg 0: flykonfigurasjon

  local CFG_OPTS = {
    -- Hale først (Stig 2026-12-20): valget avgjør om neste rad er vingeservoer eller sideror
    { key = "tail", label = "Hale", values = { "X", "V", "M", "W" }, text = function(v)
      return v == "W" and "Flyvende vinge" or v == "V" and "V-hale" or v == "M" and "M-hale" or "Kryss" end },
    -- Flyvende vinge har alltid 2 elevons: raden viser antall sideror i stedet
    { key = "rud", label = "Sideror", wingOnly = true, values = { 0, 1, 2 }, text = function(v)
      return v == 2 and "2 (CH" .. STD.ch.rudL .. " og CH" .. STD.ch.rudR .. ")" or v == 1 and "1 (CH" .. STD.ch.rud .. ")" or "Ingen" end },
    { key = "wing", label = "Vingeservoer", tailOnly = true, values = { 2, 4 }, text = function(v)
      return v == 2 and "2 (ail)" or "4 (ail + flap)" end },
    { key = "motor", label = "Motor", values = { true, false }, text = yesno },
    -- Per modell: bryteren i pilotoppsettet, eller Throttle-stikka (da er bryteren sikkerhetsbryter)
    { key = "motorCtl", label = "Motorstyring", motorOnly = true, values = { "switch", "stick" }, text = function(v)
      return v == "stick" and "Throttle-stikke" or "Bryter" end },
    { key = "thermal", label = "Thermal (FM4)", values = { true, false }, text = yesno },
    { key = "speed", label = "Speed (FM3)", values = { true, false }, text = yesno },
    { key = "launch", label = "Launch (FM2)", values = { true, false }, text = yesno },
    { key = "landing", label = "Landing (FM1)", values = { true, false }, text = yesno },
    { key = "camberMode", label = "Camber", tailOnly = true, values = { "split", "full" }, text = function(v)
      return v == "full" and "Hele området" or "Per FM" end },
  }

  function W.configScreen()
    local s = {}

    function s:enter()
      s.cfg = L.copy(st.cfg or STD.cfg)
      s.ch = L.copy(st.ch)
      local prof = loadProfile()
      s.thr = prof and prof.motor_pwr and prof.motor_pwr.ctrl == "thr"   -- valgt av piloten
      if s.cfg.camberMode == nil then s.cfg.camberMode = STD.cfg.camberMode end
    end

    local function cycle(o)
      if o.key == "motorCtl" and s.thr then L.toast("Throttle er valgt i pilotoppsettet"); return end
      local cur = s.cfg[o.key]
      local i = 1
      for k, v in ipairs(o.values) do if v == cur then i = k end end
      s.cfg[o.key] = o.values[i % #o.values + 1]
      if o.key == "tail" then
        s.ch = P.tailChannels(s.ch, s.cfg.tail)
        if s.cfg.tail == "W" then
          s.wing = s.cfg.wing
          s.cfg.wing, s.cfg.rud = 2, s.cfg.rud or s.rud or 0
        elseif cur == "W" then
          s.rud = s.cfg.rud
          s.cfg.wing, s.cfg.rud = s.wing or STD.cfg.wing, nil
        end
      end
    end

    local function store()
      local old = st.cfg
      if old and (old.wing ~= s.cfg.wing or old.tail ~= s.cfg.tail or old.motor ~= s.cfg.motor
          or old.rud ~= s.cfg.rud) then
        st.done = {}   -- nye kanaler: stegene må kjøres på nytt
      end
      -- Til eller fra flyvende vinge: utslag, camber og kalibrering fra den andre flytypen passer ikke
      -- De legges til side, så ingenting går tapt ved bytte tilbake
      if old and (old.tail == "W") ~= (s.cfg.tail == "W") then
        local from, to = old.tail == "W" and "wing" or "tail", s.cfg.tail == "W" and "wing" or "tail"
        st.kept = st.kept or {}
        st.kept[from] = { rates = st.rates, adj = st.adj, cal = st.cal }
        local k = st.kept[to] or {}
        st.rates, st.adj, st.cal = k.rates, k.adj, k.cal
        st.kept[to] = nil
      end
      -- Annen motorstyring: oppsettet må skrives for hånd (5), og failsafe settes og testes på nytt
      if old and (old.motorCtl == "stick") ~= (s.cfg.motorCtl == "stick") then
        st.done.mix = nil
        if st.check then st.check.failsafe, st.check.swwarn = nil, nil end
        st.fsSaved = nil
      end
      -- Til eller fra M-hale: en kanal får ny bruk, så failsafe i mottakeren må settes og testes på nytt
      if old and (old.tail == "M") ~= (s.cfg.tail == "M") then
        if st.check then st.check.failsafe = nil end
        st.fsSaved = nil
      end
      local moved = P.channelSig(s.ch) ~= P.channelSig(st.ch)
      if moved then st.done = {} end
      st.cfg, st.ch = s.cfg, s.ch
      P.applyChannels(st.ch)
      saveState()
      for _, c in ipairs(W.channels(s.cfg, true)) do
        L.setOutput(c.ch - 1, { name = c.name })
      end
      if moved then L.toast("Kanalene er endret: kjør 0-5 på nytt", true)
      else L.toast("Flykonfigurasjon lagret") end
      L.pop()
    end

    function s:draw(list)
      L.header("0 - Flykonfigurasjon")
      local rows = {}
      for _, o in ipairs(CFG_OPTS) do
        local w = s.cfg.tail == "W"
        if not (o.wingOnly and not w) and not (o.tailOnly and w) and not (o.motorOnly and not s.cfg.motor) then rows[#rows + 1] = o end
      end
      for i, o in ipairs(rows) do
        -- 40 px per rad: luft mellom nederste rad og knapperaden, så de er lette å treffe
        L.btn(list, 20, 56 + (i - 1) * (#rows > 8 and 39 or 40), 470, #rows > 8 and 35 or 36, o.label, function() cycle(o) end,
          { left = true, right = o.text((o.key == "motorCtl" and s.thr) and "stick" or s.cfg[o.key]) })
      end
      -- Figuren viser kanalene som er valgt her, også før de er lagret
      P.applyChannels(s.ch)
      W.plane(s.cfg, { x = 505, y = 70, w = 285 })
      P.applyChannels(st.ch)
      L.text(505, 310, "Trykk på en rad for å endre.", SMLSIZE, L.C.dim)
      L.btnRow(list, {
        { "Avbryt", function() L.pop() end },
        { "Kanaler", function() L.push(P.channelScreen(s.ch, function(ch) s.ch = ch end, s.cfg)) end },
        { "Lagre", store },
      })
    end

    return s
  end

  -- Testmiksene i steg 1-3 trenger én plass per ror under mikstaket (64). En modell nær taket
  -- (V-hale med expo) ga ror uten testmiks som ikke fulgte testbryteren. Testmiksen (REPLACE,
  -- sist) overstyrer alt på kanalen, så veiviserens egne mikser der tas ut mens steget pågår
  -- og skrives på nytt når steget avsluttes (og ved neste start hvis radioen slås av midt i).
  -- Brukes også av meny 6 (adjust.lua): s.chs er kanalene som får testmiks.
  local function makeRoom(s, extra)
    local need = #s.chs + (extra or 0) - (STD.maxMixes - L.mixTotal())
    if need <= 0 or not st.done.mix then return end
    st.pending = true   -- slås radioen av nå, skrives miksene tilbake ved neste start
    saveState()
    s.freed = true
    for k = #s.chs, 1, -1 do
      local idx = s.chs[k].ch - 1
      for i = model.getMixesCount(idx) - 1, 0, -1 do
        local m = model.getMix(idx, i)
        if m and m.name ~= L.TMP and m.name ~= L.SH then model.deleteMix(idx, i); need = need - 1 end
      end
      if need <= 0 then return end
    end
  end

  local function restoreRoom(s)
    if s.freed then s.freed = nil; W.autoWrite() end
  end
  W.makeRoom, W.restoreRoom = makeRoom, restoreRoom

  ----------------------------------------------------------------------
  -- Steg 1: servoretning. Testbryteren inne = alle ror til negativ (ned / sideror høyre).

  function W.dirScreen()
    local s = { i = 1 }

    -- Knapp n: kanal n (motoren er ikke med i steg 1)
    function s:tick()
      local n = L.keyPressed(s.keys)
      if not n then return end
      for k, x in ipairs(s.chs) do
        if x.ch == n and x.role ~= "motor" then s.i = k; return end
      end
    end

    function s:enter()
      s.prof = loadProfile()
      s.keys = L.keysNew()
      s.quick = st.done.dir   -- gjort før: Lagre og skriv på hvert ror
      s.chs = byChannel(W.channels(st.cfg, false))
      s.test = L.ctrl(s.prof.test.ctrl)
      s.state = {}
      local half = L.round(V.dirTest / 2)
      s.full = false
      for _, c in ipairs(s.chs) do L.tmpClear(c.ch) end
      makeRoom(s)
      for _, c in ipairs(s.chs) do
        -- Testbryter i ro (-100) gir 0, inne (+100) gir -dirTest
        if not L.tmpAdd(c.ch, s.test.id, -half, -half) then s.full = true end
      end
    end

    function s:leave()
      for _, c in ipairs(s.chs or {}) do L.tmpClear(c.ch) end
      restoreRoom(s)
    end

    local function reverse(c)
      local out = model.getOutput(c.ch - 1)
      local r = (out and out.revert == 1) and 0 or 1
      L.setOutput(c.ch - 1, { revert = r })
      s.state[c.ch] = r == 1 and "reversert" or "normal"
    end

    function s:draw(list)
      local G = W.G
      L.header("1 - Servoretning", s.i .. " av " .. #s.chs)
      local c = s.chs[s.i]
      local neg = lr(c and c.role)
      local hits = W.plane(st.cfg, { active = c.role,
        color = W.roleColors(s.chs, function(k) return k < s.i end, c.role) })
      local _, h = L.fit(430, 56, "CH" .. c.ch .. "  " .. c.name, 360, { DBLSIZE, MIDSIZE })
      L.text(430, 56 + h + 4, "Går roret " .. neg .. "?", MIDSIZE, L.C.act)
      G.profile(440, 215, 250, W.outV(c.ch), { arrow = 1 })
      L.shNote(s.test.label, "alle ror " .. -V.dirTest .. " % (ned)")
      L.text(430, 268, "Stiplet = nøytral. Pilen = riktig retning.", SMLSIZE, L.C.dim)
      local out = model.getOutput(c.ch - 1)
      local rev = out and out.revert == 1
      L.text(430, 325, "Retning: " .. (rev and "reversert" or "normal") .. (s.state[c.ch] and "  (endret)" or ""),
        0, rev and L.C.act or L.C.text)
      if s.full then
        L.text(12, 385, "Mikstaket (64) er nådd: noen ror får ikke testmix!", SMLSIZE, L.C.warn)
      else
        L.text(12, 385, s.quick and "Trykk på roret du vil endre." or "Trykk på et ror for å velge det.",
          SMLSIZE, L.C.dim)
      end
      local function done()
        st.done.dir = true
        saveState()
        L.toast("Servoretning ferdig")
        L.pop()
      end
      local items = { { "Avbryt", function() L.pop() end } }
      if not s.quick then
        items[#items + 1] = { "Tilbake", function() if s.i > 1 then s.i = s.i - 1 end end, { enabled = s.i > 1 } }
      end
      items[#items + 1] = { "Reverser", function() reverse(c) end }
      if not s.quick or s.i < #s.chs then
        items[#items + 1] = { "Ja, " .. neg .. " - OK", function()
          if s.i < #s.chs then s.i = s.i + 1 else done() end
        end, { color = L.C.green, primary = not s.quick } }
      end
      if s.quick then items[#items + 1] = { "Lagre og skriv", done } end
      L.btnRow(list, items)
      W.planeHits(list, hits, function(role)
        for k, x in ipairs(s.chs) do if x.role == role then s.i = k end end
      end)
      if not s.focusSet then s.focus = #items; s.focusSet = true end
    end

    return s
  end

  ----------------------------------------------------------------------
  -- Felles for steg 2 og 3: én kanal om gangen, grovt med skyver og fint med justeringspotten

  local function adjustBase(s)
    s.prof = loadProfile()
    s.adj = L.ctrl("s2")
    s.dual = L.dualNew()
    s.keys = L.keysNew()
  end

  -- Flaps: servosenteret står langt fra nøytral (ca. 30 grader ned), og flappen går fra
  -- ca. 8 grader opp til 90 grader ned. Nøytral settes med subtrim (offset) i stedet for
  -- PPM-senter, og endepunktene er absolutte (EdgeTX skalerer utslaget fra subtrim til limit).
  local FLAP = { flapL = true, flapR = true }
  function W.isFlap(role) return FLAP[role] == true end
  local function flapDeg(pct) return pct * V.flapDegPct end   -- % fra nøytral -> grader (anslag)

  -- Hopp mellom ror uten å lagre: PAGE> / PAGE<, knappene 1-6 (kanal) og trykk på flyfiguren
  -- Rorene som holdes i senter mens ett ror justeres, i prioritert rekkefølge: først
  -- samme vingehalvdel eller halen (nabororet brukes som mål), så resten. Er mikstaket
  -- nådd, mister de andre gruppene holdingen først. Uten holding følger et ror de vanlige
  -- mikserne (camber, flymodus, trim) og hopper litt når du går videre.
  local GROUP = { ailL = "L", flapL = "L", tipL = "L", ailR = "R", flapR = "R", tipR = "R",
                  elev = "T", elevL = "T", elevR = "T", rud = "T", vL = "T", vR = "T", rudL = "T", rudR = "T" }
  local function holdOrder(chs, role)
    local r = {}
    for _, x in ipairs(chs) do
      if x.role ~= role and GROUP[x.role] == GROUP[role] then r[#r + 1] = x end
    end
    for _, x in ipairs(chs) do
      if GROUP[x.role] ~= GROUP[role] then r[#r + 1] = x end
    end
    return r
  end

  -- Ror ved nøytral: navn i stor skrift, så stikkord ved siden av (eller under)
  local function title(name, tag)
    local w = L.fit(430, 56, name, 360, { DBLSIZE, MIDSIZE })
    if 430 + w + 14 + L.textSize(tag, MIDSIZE) <= 790 then L.text(430 + w + 14, 64, tag, MIDSIZE, L.C.act)
    else L.text(790, 64, tag, MIDSIZE + RIGHT, L.C.act) end
  end

  -- Senterverdi. Vanlige ror: PPM-senter i us. Flaps: % der de første 100 % er subtrim
  -- og resten går over i PPM-senter, fordi subtrim er maks ±100 % i EdgeTX og flappen
  -- kan ha nøytral nær enden av servovandringen (lite opp, mye ned).
  local function readCenter(out, flap)
    if not flap then return out.ppmCenter or 0 end
    return L.round((out.offset or 0) / 10 + (out.ppmCenter or 0) / 5.12)
  end

  local function centerFields(c, flap)
    if not flap then return { ppmCenter = c } end
    local o = L.clamp(c, -100, 100)
    return { offset = o * 10, ppmCenter = L.round((c - o) * 5.12) }
  end

  -- Knapperaden i steg 2 og 3. Første gang: Avbryt, Tilbake, ekstra, Lagre -> neste.
  -- Er steget gjort før (quick), byttes Tilbake mot Lagre og skriv, så ett ror kan endres
  -- uten å bla gjennom resten. Rullehjulet starter på Lagre og skriv (L.run: primary).
  -- alwaysPrev: Tilbake også når steget er gjort før (steg 3)
  function W.saveItems(quick, cancel, prev, hasPrev, extra, nextLabel, confirm, alwaysPrev)
    local items = { { "Avbryt", cancel } }
    if not quick or alwaysPrev then items[#items + 1] = { "Tilbake", prev, { enabled = hasPrev } } end
    items[#items + 1] = extra
    if nextLabel then
      items[#items + 1] = { nextLabel, function() confirm() end, { primary = not quick } }
    end
    if quick then items[#items + 1] = { "Lagre og skriv", function() confirm(true) end }
    elseif not nextLabel then items[#items + 1] = { "Lagre - ferdig", function() confirm() end } end
    return items
  end

  -- Steg 2: senter. PPM-senter (us fra 1500) på vanlige ror, subtrim (%) på flaps.
  function W.centerScreen()
    local s = { i = 1 }
    local go, closeLimits   -- definert under

    local function setup()
      local c = s.chs[s.i]
      -- Alle rorene holdes i senter (samme gruppe først), så et ferdig ror kan brukes som
      -- mål for det neste og ikke hopper. Aktivt ror først, i tilfelle mikstaket nås.
      s.tmpOk, s.held = L.tmpActive(s.chs, c.ch, 0, maxSource(), holdOrder(s.chs, c.role))
      local out = model.getOutput(c.ch - 1) or {}
      s.flap = FLAP[c.role]
      s.max = s.flap and V.flapCenterMax or V.centerMax
      s.orig = { offset = out.offset or 0, ppmCenter = out.ppmCenter or 0,
                 min = out.min or -1000, max = out.max or 1000 }
      s.c0 = L.clamp(readCenter(out, s.flap), -s.max, s.max)
      s.c = s.c0
      -- EdgeTX lar ikke subtrim gå forbi endepunktene: åpne dem mens flappen sentreres
      s.limOpen = s.flap
      if s.flap then L.setOutput(c.ch - 1, { min = -1500, max = 1500 }) end
      s.written = s.c0
      s.rev = out.revert == 1
      -- Med grovkontroll: potten finjusterer. Uten: potten dekker hele området.
      s.fine = s.dual.coarse and (s.flap and V.flapCenterFine or V.centerFine)
        or s.max * 100 / V.centerPot
      L.dualStart(s.dual, true)   -- begge kontrollene må i midten før justeringen starter
    end

    function s:enter()
      adjustBase(s)
      s.quick = st.done.center   -- gjort før: Lagre og skriv på hvert ror
      s.chs = W.channels(st.cfg, false)
      for _, x in ipairs(s.chs) do L.tmpClear(x.ch) end
      makeRoom(s)
      setup()
    end

    function s:leave()
      closeLimits()
      for _, x in ipairs(s.chs or {}) do L.tmpClear(x.ch) end
      restoreRoom(s)
    end

    function s:tick()
      local n = L.keyPressed(s.keys)
      if n then
        for k, x in ipairs(s.chs) do
          if x.ch == n and k ~= s.i then go(k) return end
        end
      end
      local c = s.chs[s.i]
      local d = L.dualDelta(s.dual, s.fine, s.max)
      if not d then return end
      local v = s.c0 + L.round(d)
      s.c = L.clamp(v, -s.max, s.max)
      -- Ved maks: start på nytt herfra, slik at verdien følger kontrollene tilbake med en gang
      if v ~= s.c then s.c0 = s.c; L.dualRebase(s.dual) end
      if s.c ~= s.written then
        L.setOutput(c.ch - 1, centerFields(s.c, s.flap))
        s.written = s.c
      end
    end

    local function restore()
      L.setOutput(s.chs[s.i].ch - 1, s.orig)
      s.limOpen = false
    end

    -- Endepunktene tilbake etter sentrering av flap. Ligger nytt senter utenfor et
    -- endepunkt, flyttes endepunktet ut, og den siden må justeres i steg 3 igjen.
    function closeLimits()
      if not s.limOpen then return end
      s.limOpen = false
      local c = s.chs[s.i]
      local o = L.clamp(s.c, -100, 100) * 10
      local mn, mx = s.orig.min, s.orig.max
      st.done.lim = st.done.lim or {}
      if mn > o - 50 then mn = math.max(-1500, o - 50); st.done.lim[c.role .. "-"] = nil end
      if mx < o + 50 then mx = math.min(1500, o + 50); st.done.lim[c.role .. "+"] = nil end
      L.setOutput(c.ch - 1, { min = mn, max = mx })
    end

    -- Til et annet ror uten å lagre: det aktive roret får tilbake verdien det hadde
    function go(i)
      restore()
      s.i = (i - 1) % #s.chs + 1
      setup()
    end

    function s:onEvent(e)
      if L.isPageNext(e) then go(s.i + 1) return true end
      if L.isPagePrev(e) then go(s.i - 1) return true end
      return false
    end

    -- out: lagre dette roret og gå ut (Lagre og skriv), uten å gå gjennom resten
    local function confirm(out)
      closeLimits()
      saveState()
      if s.i < #s.chs and not out then
        s.i = s.i + 1
        setup()
      else
        st.done.center = true
        saveState()
        L.toast("Senter ferdig")
        L.pop()
      end
    end

    local function cancel()
      restore()
      L.pop()
    end

    function s:back() cancel() end

    function s:draw(list)
      local G = W.G
      local c = s.chs[s.i]
      L.header("2 - Senter (nøytral)", "CH" .. c.ch .. " - " .. s.i .. " av " .. #s.chs)
      local hits = W.plane(st.cfg, { active = c.role,
        color = W.roleColors(s.chs, function(k) return k < s.i end, c.role) })
      local M = s.max
      if s.flap then
        title(c.name, "I FLUKT")
        L.text(430, 106, "Still flappen i flukt: " .. L.dualLabel(s.dual) .. ".", SMLSIZE, L.C.dim)
        L.text(430, 126, "Subtrim, over 100 % også PPM-senter.", SMLSIZE, L.C.dim)
        -- Anslag: servosenter = flapZeroDeg ned, subtrim opp løfter flappen
        G.profile(440, 172, 220, flapDeg(s.c) - V.flapZeroDeg, { deg = 1, neutralColor = G.C.ok })
        L.text(430, 238, (s.c >= 0 and "+" or "") .. s.c .. " %", DBLSIZE)
        local f = centerFields(s.c, true)
        L.text(790, 246, f.ppmCenter ~= 0 and (L.round(f.offset / 10) .. " % + " .. f.ppmCenter .. " us")
          or ("subtrim " .. L.round(s.c * 5.12) .. " us"), MIDSIZE + RIGHT)
        -- Strekene ved ±100 % viser hvor subtrim er full og PPM-senter tar over
        G.bar(440, 302, 340, 10, s.c, -M, M, { dot = G.C.act, labels = true,
          marks = { { 0, G.C.white }, { -100, G.C.edge }, { 100, G.C.edge } } })
        L.mixWarn(s.tmpOk, s.held, 430, 340, "Grønn stiplet = i flukt med profilen")
        if math.abs(s.c) >= M then
          L.text(430, 362, "Maks. Flytt servoarmen ett hakk.", SMLSIZE, L.C.warn)
        elseif math.abs(s.c) > 100 then
          L.text(430, 362, "Over 100 %: resten er PPM-senter.", SMLSIZE, L.C.dim)
        end
      else
        title(c.name, "SENTER")
        L.text(430, 106, "Still roret nøytralt: " .. L.dualLabel(s.dual) .. ".", SMLSIZE, L.C.dim)
        -- Forsterket visning: 100 us vises som 25 % utslag. PPM-senter kommer etter reversering.
        G.profile(440, 172, 220, (s.rev and -1 or 1) * s.c / 400, { neutralColor = G.C.ok })
        L.text(430, 238, (s.c >= 0 and "+" or "") .. s.c .. " us", DBLSIZE)
        L.text(790, 246, (1500 + s.c) .. " us", MIDSIZE + RIGHT)
        local Wn = V.centerWarn
        G.bar(440, 302, 340, 10, s.c, -M, M, { dot = G.C.act, labels = true, marks = { { 0, G.C.white } },
          zones = { { -M, -Wn, G.C.yellow }, { Wn, M, G.C.yellow }, { -M, -M * 0.9, G.C.red }, { M * 0.9, M, G.C.red } } })
        L.mixWarn(s.tmpOk, s.held, 430, 340, "Grønn stiplet = i flukt med profilen")
        if math.abs(s.c) >= M then
          L.text(430, 362, "Maks " .. M .. " us. Juster stag/servoarm.", SMLSIZE, L.C.warn)
        elseif math.abs(s.c) > Wn then
          L.text(430, 362, "Over " .. Wn .. " us: juster stag/servoarm.", SMLSIZE, L.C.warn)
        end
      end
      L.dualHint(s.dual, 12, 385)
      L.dualWait(s.dual, 430, 362)
      L.text(12, 362, "PAGE>/< eller 1-6: hopp uten å lagre", SMLSIZE, L.C.dim)
      local more = s.i < #s.chs
      L.btnRow(list, W.saveItems(s.quick, cancel, function() go(s.i - 1) end, s.i > 1,
        { "Nullstill pot", function() s.c0 = s.c; L.dualStart(s.dual, true) end },
        more and ("Lagre -> CH" .. s.chs[s.i + 1].ch), confirm))
      W.planeHits(list, hits, function(role)
        for k, x in ipairs(s.chs) do
          if x.role == role and k ~= s.i then go(k) return end
        end
      end)
    end

    return s
  end

  -- Steg 3: endepunkter, negativ side og så positiv side per kanal
  function W.limitScreen()
    local s = { k = 1 }
    local go, toChannel   -- hopp uten å lagre (under)

    local function setup()
      local e = s.entries[s.k]
      -- Aktivt ror til utslaget (først, i tilfelle mikstaket), de andre i senter
      s.tmpOk, s.held = L.tmpActive(s.chs, e.ch.ch, 100 * e.side, maxSource(), holdOrder(s.chs, e.ch.role))
      local out = model.getOutput(e.ch.ch - 1) or {}
      local field = e.side < 0 and "min" or "max"
      s.field = field
      s.flap = FLAP[e.ch.role]
      s.ofs = L.round((out.offset or 0) / 10)
      s.orig = out[field] or (e.side * 1000)
      local cur = L.round(s.orig / 10)
      -- Første gang: lite utslag (20 %) i riktig retning fra nøytral, så servoen ikke
      -- går mot stopp. Er siden lagret før, startes det fra den lagrede verdien.
      s.key = e.ch.role .. (e.side < 0 and "-" or "+")
      if not (st.done.lim and st.done.lim[s.key]) then
        cur = (s.flap and s.ofs or 0) + V.limitStart * e.side
      end
      s.ppmC = out.ppmCenter or 0
      local lo, hi = s.range(e)
      cur = L.clamp(cur, lo, hi)
      s.L0 = cur
      s.L = cur
      s.fine = s.dual.coarse and V.limitFine or (s.flap and V.flapLimitSpan or V.limitSpan)
      L.dualStart(s.dual, true)   -- begge kontrollene må i midten før justeringen starter
      L.setOutput(e.ch.ch - 1, { [field] = cur * 10 })
      s.written = cur
    end

    function s:enter()
      adjustBase(s)
      s.quick = st.done.limits   -- gjort før: Lagre og skriv på hver side
      s.chs = W.channels(st.cfg, false)
      for _, x in ipairs(s.chs) do L.tmpClear(x.ch); L.shClear(x.ch) end
      -- Testbryteren inne: alle ror i nøytral (RMsh sist på kanalen vinner over testmiksen),
      -- så du kan se utslaget mot nøytral underveis. Trenger én plass til per ror.
      local test = s.prof.test and L.ctrl(s.prof.test.ctrl)
      local sw = test and L.switchIndex(test.key, 1)
      local MAXS = maxSource()
      makeRoom(s, sw and #s.chs or 0)
      s.shChs = {}
      if sw and MAXS then
        for _, x in ipairs(s.chs) do
          if L.shAdd(x.ch, MAXS, sw) then s.shChs[#s.shChs + 1] = x.ch end
        end
      end
      s.shLabel = #s.shChs == #s.chs and test.label or nil
      s.shBlocked = sw and MAXS and not s.shLabel and test.label or nil
      s.entries = {}
      for _, c in ipairs(s.chs) do
        s.entries[#s.entries + 1] = { ch = c, side = -1 }
        s.entries[#s.entries + 1] = { ch = c, side = 1 }
      end
      setup()
    end

    function s:leave()
      for _, x in ipairs(s.chs or {}) do L.tmpClear(x.ch) end
      for _, ch in ipairs(s.shChs or {}) do L.shClear(ch) end
      s.shChs = {}
      restoreRoom(s)
    end

    local function limits(e)
      -- Maks signal: 1500 +/- 768 us (150 %). Senteret spiser plass på den ene siden.
      if e.side < 0 then
        return math.ceil((-768 - s.ppmC) / 5.12), -10
      end
      return 10, math.floor((768 - s.ppmC) / 5.12)
    end

    -- Lovlig område for limit på denne siden: innenfor maks signal og på riktig side av subtrim
    function s.range(e)
      local lo, hi = limits(e)
      lo, hi = math.max(lo, -150), math.min(hi, 150)
      if e.side < 0 then hi = math.min(hi, s.ofs - 5) else lo = math.max(lo, s.ofs + 5) end
      return lo, hi
    end

    function s:tick()
      local n = L.keyPressed(s.keys)
      if n then toChannel(n) return end
      local e = s.entries[s.k]
      local lo, hi = s.range(e)
      local d = L.dualDelta(s.dual, s.fine, V.coarseLimitSpan)
      if not d then return end
      local v = s.L0 + L.round(d)
      s.L = L.clamp(v, lo, hi)
      s.atMax = (v ~= s.L)
      if s.atMax then s.L0 = s.L; L.dualRebase(s.dual) end
      if s.L ~= s.written then
        L.setOutput(e.ch.ch - 1, { [s.field] = s.L * 10 })
        s.written = s.L
      end
    end

    -- Til en annen side/et annet ror uten å lagre: aktiv side får tilbake verdien den hadde
    function go(k)
      local e = s.entries[s.k]
      L.setOutput(e.ch.ch - 1, { [s.field] = s.orig })
      s.k = (k - 1) % #s.entries + 1
      setup()
    end

    function s:onEvent(e)
      if L.isPageNext(e) then go(s.k + 1) return true end
      if L.isPagePrev(e) then go(s.k - 1) return true end
      return false
    end

    -- Knapp n: kanal n, første side. Står du alt på kanalen, byttes side.
    function toChannel(n)
      local cur = s.entries[s.k]
      for k, x in ipairs(s.entries) do
        if x.ch.ch == n and (cur.ch.ch ~= n and x.side == -1 or cur.ch.ch == n and x.side ~= cur.side) then
          go(k) return
        end
      end
    end

    local function confirm(out)
      st.done.lim = st.done.lim or {}
      st.done.lim[s.key] = true
      saveState()
      if s.k < #s.entries and not out then
        s.k = s.k + 1
        setup()
      else
        st.done.limits = true
        saveState()
        L.toast("Endepunkter ferdig")
        L.pop()
      end
    end

    local function cancel()
      local e = s.entries[s.k]
      L.setOutput(e.ch.ch - 1, { [s.field] = s.orig })
      L.pop()
    end

    function s:back() cancel() end

    function s:draw(list)
      local G = W.G
      local e = s.entries[s.k]
      local neg, pos = lr(e.ch.role)
      local sideName = e.side < 0 and neg or pos
      L.header("3 - Endepunkter", "CH" .. e.ch.ch .. " " .. sideName .. " - " .. s.k .. " av " .. #s.entries)
      local hits = W.plane(st.cfg, { active = e.ch.role,
        color = W.roleColors(s.chs, function(k) return 2 * k < s.k end, e.ch.role) })
      if s.shLabel or s.shBlocked then L.shNote(s.shLabel or s.shBlocked, "alle ror i nøytral", not s.shLabel) end
      title(e.ch.name, sideName)
      L.text(430, 106, "CH" .. e.ch.ch .. " - " .. s.field .. "-limit" ..
        (math.abs(s.L) > 100 and " - Extended limits" or ""), SMLSIZE, L.C.dim)
      local lo, hi = s.range(e)
      local room = e.side < 0 and lo or hi
      if s.flap then
        local goal = e.side < 0 and -V.flapDownDeg or V.flapUpDeg
        L.text(430, 126, "Mål: ca. " .. math.abs(goal) .. " grader " .. string.lower(sideName) ..
          (e.side < 0 and ", stopp mekanisk" or ""), SMLSIZE, L.C.dim)
        G.profile(440, 172, 220, flapDeg(s.L - s.ofs), { deg = 1, limit = flapDeg(room - s.ofs), target = goal })
      else
        G.profile(440, 172, 220, s.L / 100, { limit = room / 100 })
      end
      local us = L.round(1500 + s.ppmC + s.L * 5.12)
      L.text(430, 238, s.L .. " %", DBLSIZE)
      if s.flap then
        L.text(790, 240, "ca. " .. math.abs(L.round(flapDeg(s.L - s.ofs))) .. " grader", MIDSIZE + RIGHT)
        L.text(790, 276, us .. " us", SMLSIZE + RIGHT, L.C.dim)
      else
        L.text(790, 246, us .. " us", MIDSIZE + RIGHT)
      end
      local marks = { { -100, G.C.edge }, { 100, G.C.edge }, { 0, G.C.white }, { room, G.C.ok } }
      if s.flap then marks[#marks + 1] = { s.ofs, G.C.act } end
      G.bar(440, 302, 340, 10, s.L, -150, 150, { labels = true, marks = marks })
      L.mixWarn(s.tmpOk, s.held, 430, 340, s.flap and "Grønn = maks plass. Hvit = mål. Oransje = nøytral."
        or "Grønn stiplet = maks plass")
      if s.atMax then
        L.text(430, 362, "Ingen plass igjen (maks signal).", SMLSIZE, L.C.warn)
      elseif math.abs(s.L) > 100 then
        L.text(430, 362, "Over 100 %: slå på Extended limits.", SMLSIZE, L.C.warn)
      end
      L.dualHint(s.dual, 12, 385)
      L.dualWait(s.dual, 430, 362)
      L.text(12, 362, "PAGE>/< eller 1-6: hopp uten å lagre", SMLSIZE, L.C.dim)
      L.btnRow(list, W.saveItems(s.quick, cancel, function() go(s.k - 1) end, s.k > 1,
        { "Nullstill pot", function() s.L0 = s.L; L.dualStart(s.dual, true) end },
        s.k < #s.entries and "Lagre -> neste", confirm, true))
      W.planeHits(list, hits, function(role)
        for k, x in ipairs(s.entries) do
          if x.ch.role == role and x.side == -1 and k ~= s.k then go(k) return end
        end
      end)
    end

    return s
  end

  return W
end
