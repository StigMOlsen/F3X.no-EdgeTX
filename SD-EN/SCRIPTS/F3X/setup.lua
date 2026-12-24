-- Steg 5: skriver hele oppsettet til modellen ut fra flykonfig, pilotprofil,
-- utslag (steg 4) og justeringene (meny 6): kurver, mikser, logiske brytere,
-- flymoduser, spesialfunksjoner og timere. Kan kjøres på nytt når som helst;
-- alle verdier ligger i fremdriftsfilen til modellen.
-- Fortegn (bestemt): negativ = ror ned / sideror høyre.

return function(L, STD, W)
  local S = {}
  local V = STD.values
  local C = STD.curves
  local LS = STD.ls
  local VCH = STD.vch

  -- Fortegn ved stikke til høyre / fremover
  local WING_AIL = { ailL = -1, ailR = 1, tipL = -1, tipR = 1 }
  local FLAPS = { flapL = -1, flapR = 1 }
  local FUNCS = {
    ailL = { { "ail", -1 } }, ailR = { { "ail", 1 } }, tipL = { { "ail", -1 } }, tipR = { { "ail", 1 } },
    elev = { { "ele", -1 } }, rud = { { "rud", -1 } },
    -- M-hale: halvdelene går sammen på høyderor og hver sin vei på sideror (høyre: høyre bakkant
    -- opp, venstre ned). Motsatt av V-halen, fordi halvdelene er vinklet ned. Balanseror er valgfritt.
    elevL = { { "ele", -1 }, { "rud", -1 }, { "ail", -1 } }, elevR = { { "ele", -1 }, { "rud", 1 }, { "ail", 1 } },
    vL = { { "ele", -1 }, { "rud", 1 } }, vR = { { "ele", -1 }, { "rud", -1 } },
    rudL = { { "rud", -1 } }, rudR = { { "rud", -1 } },
  }
  -- Flyvende vinge: balanseror og høyderor på samme ror (elevons)
  local ELEVON = { ailL = { { "ail", -1 }, { "ele", -1 } }, ailR = { { "ail", 1 }, { "ele", -1 } } }
  local function isWing(cfg) return cfg ~= nil and cfg.tail == "W" end
  S.isWing = isWing
  -- Motoren styres av Throttle-stikka (valgt i pilotoppsettet, eller per modell i steg 0). Da er motorbryteren en
  -- sikkerhetsbryter, og stikka kan ikke være butterfly samtidig.
  local function motorStick(cfg, prof)
    if not (cfg and cfg.motor) then return false end
    return cfg.motorCtl == "stick" or (prof ~= nil and prof.motor_pwr ~= nil and prof.motor_pwr.ctrl == "thr")
  end
  S.motorStick = motorStick
  -- Butterfly-kontrollen når modellen bruker butterfly, ellers nil
  function S.crowCtrl(cfg, prof)
    if isWing(cfg) or motorStick(cfg, prof) then return nil end
    local c = prof and prof.crow and L.ctrl(prof.crow.ctrl)
    return c and c.id and c or nil
  end
  local function funcsOf(cfg, role) return (isWing(cfg) and ELEVON[role]) or FUNCS[role] or {} end
  local RUD_SIGN = { rud = -1, vL = 1, vR = -1, rudL = -1, rudR = -1 }
  local MTAIL = { elevL = true, elevR = true }
  local ELEV = { elev = true, elevL = true, elevR = true, vL = true, vR = true }
  local SRC_NAMES = { ail = { "ail", "Ail", "AIL" }, ele = { "ele", "Ele", "ELE" }, rud = { "rud", "Rud", "RUD" } }
  local MIX_NAMES = { ail = "Ail", ele = "Ele", rud = "Rud" }
  local CURVE_NAMES = { flapL = "CFL", flapR = "CFR", ailL = "CAL", ailR = "CAR", tipL = "CTL", tipR = "CTR" }
  S.WING_AIL, S.FLAPS = WING_AIL, FLAPS
  -- Rorene som er høyderor (sideror) i denne flykonfigen
  local function isElev(cfg, role) return ELEV[role] or (isWing(cfg) and ELEVON[role] ~= nil) end
  local function rolesWhere(cfg, test)
    local t = {}
    for _, c in ipairs(W.channels(cfg, false)) do if test(c.role) then t[#t + 1] = c.role end end
    return t
  end
  function S.elevRoles(cfg) return rolesWhere(cfg, function(r) return isElev(cfg, r) end) end
  function S.rudRoles(cfg) return rolesWhere(cfg, function(r) return RUD_SIGN[r] ~= nil end) end

  -- Kalibrering av høyre side mot venstre (Stig 2026-11-09): mekanikken gir ofte ulikt
  -- utslag på f.eks. 50 % selv om endepunktene er like. Høyre ror får en 9-punkts
  -- utgangskurve (Outputs -> Curve) med 3 punkter hver vei: ±25, ±50, ±75 % av kanalen.
  -- Endepunktene (±100) og senter (0) ligger fast; de settes i steg 2 og 3.
  -- st.cal[høyre rolle] = { k-75, k-50, k-25, k25, k50, k75 } i % (rettelse på kanalverdien).
  S.CAL_PAIRS = {
    { l = "ailL", r = "ailR", curve = "calAilR", name = "KaA" },
    { l = "flapL", r = "flapR", curve = "calFlapR", name = "KaF" },
    { l = "tipL", r = "tipR", curve = "calTipR", name = "KaT" },
    { l = "vL", r = "vR", curve = "calVR", name = "KaV" },
    { l = "elevL", r = "elevR", curve = "calVR", name = "KaE" },   -- M-hale: samme kurve, aldri begge
  }
  S.CAL_X = { -75, -50, -25, 25, 50, 75 }
  S.CAL_MAX = 30   -- største rettelse i % per punkt

  -- Parene der begge rorene er i bruk i denne flykonfigen
  function S.calPairs(cfg)
    local have, t = {}, {}
    for _, c in ipairs(W.channels(cfg, false)) do have[c.role] = c end
    for _, p in ipairs(S.CAL_PAIRS) do
      if have[p.l] and have[p.r] then
        t[#t + 1] = { l = have[p.l], r = have[p.r], curve = p.curve, name = p.name }
      end
    end
    return t
  end

  function S.calValues(st, role)
    st.cal = st.cal or {}
    st.cal[role] = st.cal[role] or { 0, 0, 0, 0, 0, 0 }
    return st.cal[role]
  end

  local function calActive(st, role)
    for _, v in ipairs((st.cal or {})[role] or {}) do if v ~= 0 then return true end end
    return false
  end

  -- Kurvens y-verdier: -100, -75+k, -50+k, -25+k, 0, 25+k, 50+k, 75+k, 100
  function S.calCurveY(st, role)
    local k = S.calValues(st, role)
    local y = { -100 }
    for i, x in ipairs(S.CAL_X) do
      if i == 4 then y[#y + 1] = 0 end
      y[#y + 1] = x + k[i]
    end
    y[#y + 1] = 100
    return y
  end

  local ALL_FM = 511                       -- 9 flymoduser, bit satt = mixen er av i den modusen
  local function only(fm) return ALL_FM - 2 ^ fm end
  local function xDead() return 100 - 2 * V.crowDead end   -- crow starter her (Throttle-enden er +100)

  local function src(names) return L.findSource(names) end
  local function chSrc(ch) return L.findSource({ "ch" .. ch, "CH" .. ch }) end

  ----------------------------------------------------------------------
  -- Utslag per ror og side (steg 4)

  function S.rateKey(role, f, sd) return role .. "." .. f .. (sd > 0 and "+" or "-") end

  local function sign(role, f)
    for _, x in ipairs(ELEVON[role] or FUNCS[role] or {}) do if x[1] == f then return x[2] end end
    return 1
  end

  function S.rateDefault(role, f, sd, cfg)
    if isWing(cfg) and ELEVON[role] then return f == "ele" and V.elvnEle or V.elvnAil end
    local out = sign(role, f) * sd
    if WING_AIL[role] then return out < 0 and V.ailDown or 100 end
    if MTAIL[role] then return f == "ele" and V.mtailEle or f == "rud" and V.mtailRud or V.mtailAil end
    if role == "vL" or role == "vR" then return f == "ele" and V.vtailEle or V.vtailRud end
    return 100
  end

  function S.rate(st, role, f, sd)
    return (st.rates and st.rates[S.rateKey(role, f, sd)]) or S.rateDefault(role, f, sd, st.cfg)
  end

  local STICK = { ail = { "right", "left" }, ele = { "forward", "back" }, rud = { "right", "left" } }

  -- Liste over alt som stilles i steg 4, i kanalrekkefølge
  function S.rateEntries(cfg)
    local list = {}
    for _, c in ipairs(W.channels(cfg, false)) do
      for _, f in ipairs(funcsOf(cfg, c.role)) do
        for _, sd in ipairs({ 1, -1 }) do
          local out = f[2] * sd
          local dir
          if MTAIL[c.role] or (isWing(cfg) and ELEVON[c.role]) then
            dir = (f[1] == "ele" and "elevator " or f[1] == "rud" and "rudder " or "aileron ") .. (out < 0 and "down" or "up")
          elseif f[1] == "rud" and (c.role == "rud" or c.role == "rudL" or c.role == "rudR") then dir = out < 0 and "right" or "left"
          elseif f[1] == "rud" then dir = "rudder " .. (sd > 0 and "right" or "left")
          else dir = out < 0 and "down" or "up" end
          list[#list + 1] = { role = c.role, ch = c.ch, f = f[1], sd = sd, sign = f[2],
            key = S.rateKey(c.role, f[1], sd),
            label = c.name .. "  " .. dir, stick = MIX_NAMES[f[1]] .. " stick " .. STICK[f[1]][sd > 0 and 1 or 2] }
        end
      end
    end
    return list
  end

  ----------------------------------------------------------------------
  -- Standardverdier for justeringene (meny 6)

  function S.isMtail(role) return MTAIL[role] == true end
  -- Elevons og M-hale: summen av balanseror og høyderor når begge går samme vei (over 100 % = endestopp).
  -- r er en rad fra rateEntries, v er verdien som stilles. nil for andre ror.
  function S.elevonSum(st, r, v)
    if MTAIL[r.role] then   -- høyderor, sideror og balanseror samme vei
      local out, sum = r.sign * r.sd, v
      for _, f in ipairs(FUNCS[r.role]) do
        if f[1] ~= r.f then sum = sum + S.rate(st, r.role, f[1], out * f[2]) end
      end
      return sum
    end
    if not (isWing(st.cfg) and ELEVON[r.role]) then return nil end
    local other = r.f == "ail" and "ele" or "ail"
    return v + S.rate(st, r.role, other, r.sign * r.sd * sign(r.role, other))
  end

  function S.defaults(st)
    st.rates = st.rates or {}
    local a = st.adj or {}
    a.camber = a.camber or {}
    a.crow = a.crow or {}
    a.snapShare = a.snapShare or {}
    for role in pairs(CURVE_NAMES) do
      local c = a.camber[role]
      if c and c[1] ~= nil then
        -- Gammelt format: {Termikk, Midt, Speed} per ror, skalert med «hele vingen»
        -- (camScale, % av veien fra Midt). Regnes om til maks og min per flymodus.
        local k = a.camScale or { tMax = 100, tMin = 0, sMax = 100, sMin = 0 }
        local function at(y, pct) return L.round(c[2] + (pct or 0) / 100 * (y - c[2])) end
        c = { tMax = at(c[1], k.tMax), tMin = at(c[1], k.tMin), sMax = at(c[3], k.sMax), sMin = at(c[3], k.sMin) }
        a.camber[role] = c
      end
      if not c then a.camber[role] = L.copy(FLAPS[role] and V.camber.flap or V.camber.ail) end
      if not a.crow[role] then a.crow[role] = FLAPS[role] and V.crowFlap or V.crowAil end
      if not a.snapShare[role] then a.snapShare[role] = FLAPS[role] and V.snapShare.flap or V.snapShare.ail end
    end
    a.camScale = nil
    a.crowRed = a.crowRed or V.crowRed
    a.crowDiff = a.crowDiff or V.crowDiff
    a.camDiffMin = a.camDiffMin or V.camDiffMin
    a.camDiffMax = a.camDiffMax or V.camDiffMax
    a.diffTrim = a.diffTrim or V.diffTrim
    a.vdiffTrim = a.vdiffTrim or V.vdiffTrim
    a.expo = a.expo or {}
    for k, v in pairs(V.expo) do if a.expo[k] == nil then a.expo[k] = v end end
    a.eleComp = a.eleComp or { 0, 0, 0, 0, 0, 0, 0 }
    a.ailRud = a.ailRud or L.copy(V.ailRud)
    a.snap = a.snap or L.copy(V.snap)
    if a.afDown == nil and a.ailFlap then
      -- Gammelt format: ned i % per flymodus (og en stund opp i % av ned). Største verdi blir
      -- ned, opp likt (eller etter forholdet), og flymodusene får sin andel av den.
      local d = 0
      for _, v in pairs(a.ailFlap) do d = math.max(d, v) end
      a.afDown = d
      a.afUp = L.round(d * (a.ailFlapUp or 100) / 100)
      a.afFM = {}
      for fm = 0, 4 do a.afFM[fm] = d > 0 and L.round((a.ailFlap[fm] or 0) * 100 / d) or V.afFM[fm] end
    end
    a.ailFlap, a.ailFlapUp = nil, nil
    a.afDown = a.afDown or V.afDown
    a.afUp = a.afUp or V.afUp
    a.afFM = a.afFM or L.copy(V.afFM)
    a.motor = a.motor or L.copy(V.motorLevels)
    a.motorEle = a.motorEle or V.motorEle
    a.fadeIn, a.fadeOut = a.fadeIn or {}, a.fadeOut or {}
    for _, g in ipairs(S.FADE_GROUPS) do
      a.fadeIn[g.key] = a.fadeIn[g.key] or V.fade
      a.fadeOut[g.key] = a.fadeOut[g.key] or V.fade
    end
    st.adj = a
    return a
  end

  -- Overgangstid mellom flymoduser (fadeIn og fadeOut hver for seg, tideler sekund, 0-fadeMax),
  -- stilles i meny 6 for Normal, Speed, Termikk og motor-FM-ene (felles). Landing og Launch har fast V.fade.
  S.FADE_GROUPS = {
    { key = "normal", name = "Normal", fms = { 0 } },
    { key = "thermal", name = "Thermal", fms = { 4 } },
    { key = "speed", name = "Speed", fms = { 3 } },
    { key = "motor", name = "Motor", fms = { 5, 6, 7 } },
  }
  local FADE_KEY = {}
  for _, g in ipairs(S.FADE_GROUPS) do for _, fm in ipairs(g.fms) do FADE_KEY[fm] = g.key end end
  -- Inn- og ut-tid for flymodusen. Overgang A -> B: A tones ut med sin ut-tid og B inn med
  -- sin inn-tid (EdgeTX), så hver overgang kan få sin egen tid.
  function S.fadeFor(st, fm)
    local k = FADE_KEY[fm]
    local a = st and st.adj
    local i = k and a and a.fadeIn and a.fadeIn[k]
    local o = k and a and a.fadeOut and a.fadeOut[k]
    return L.clamp(i or V.fade, 0, V.fadeMax), L.clamp(o or V.fade, 0, V.fadeMax)
  end

  -- Skriv overgangstiden for én gruppe straks: hele flymodusen fra planen, som ved skriving
  function S.applyFade(st, prof, key)
    if not model.setFlightMode then return end
    local p = S.plan(st.cfg, prof, st)
    for _, g in ipairs(S.FADE_GROUPS) do
      if g.key == key then
        for _, fm in ipairs(g.fms) do
          local t = p.fms[fm]
          if t and t.name ~= "" then pcall(model.setFlightMode, fm, t) end
        end
      end
    end
  end

  -- Flymodusene som brukes på denne modellen (FM-nummer)
  function S.usedFMs(cfg, prof)
    local list = { 0 }
    local function has(k) local a = prof[k]; return a and a.ctrl and a.pos ~= nil end
    -- Flyvende vinge har ikke butterfly: Landing (auto) ville fulgt en stikke uten funksjon og
    -- sperret motoren. Der finnes Landing bare på egen bryter.
    if cfg.landing and prof.landing and not prof.landing.none and not (prof.landing.auto
        and (isWing(cfg) or motorStick(cfg, prof) or not (prof.crow and prof.crow.ctrl))) then list[#list + 1] = 1 end
    if cfg.launch and has("launch") then list[#list + 1] = 2 end
    if cfg.speed and has("speed") then list[#list + 1] = 3 end
    if cfg.thermal and has("thermal") then list[#list + 1] = 4 end
    return list
  end

  -- Motor-FM-ene (FM-nummer). Tom liste uten motor eller motorbryter.
  function S.motorFMs(cfg, prof)
    local on = prof.motor_on
    if not (cfg.motor and on and on.ctrl and on.pos ~= nil) then return {} end
    if motorStick(cfg, prof) then return { 5 } end
    local pw = prof.motor_pwr and L.ctrl(prof.motor_pwr.ctrl)
    if pw and pw.type == "3pos" then return { 5, 6, 7 } end
    return { 5 }
  end

  -- FM der verdiene per flymodus hentes fra (motor-FM bruker Normal)
  function S.valueFM(fm)
    return (fm or 0) >= 5 and 0 or (fm or 0)
  end

  -- Kikkflapp brukes ikke i Landing
  S.SNAP_SKIP = { [1] = true }

  -- Differensial-trim: aileron (T3) og sideroret på V-halen (T5). Diff-mixen er ned-siden av
  -- utslaget ganget med trimområdet, og DiffT ganger den med trimmen. Full trim endrer altså
  -- ned-utslaget med diffTrim (vdiffTrim) % av utslaget, den ene eller den andre veien.
  S.DIFF = { ailL = "ail", ailR = "ail", vL = "rud", vR = "rud" }
  function S.diffWeight(st, role)
    local f = S.DIFF[role]
    local sg = sign(role, f)
    local pct = f == "ail" and st.adj.diffTrim or st.adj.vdiffTrim
    return L.round(-sg * S.rate(st, role, f, -sg) * pct / 100)
  end

  -- Expo som i EdgeTX: x i -1..1, k > 0 = mykt rundt senter. Brukes i crow-kurven og grafen.
  function S.expo(x, k)
    if k == 0 then return x end
    local function eu(u, q) return (q * u ^ 3 + (100 - q) * u) / 100 end
    local u = math.abs(x)
    local y = k > 0 and eu(u, k) or 1 - eu(1 - u, -k)
    return x < 0 and -y or y
  end
  local EXPO_CH = { ail = VCH.expoAil, ele = VCH.expoEle, rud = VCH.expoRud }

  -- Vekt for CDiff: ved full crow fjernes (100 - crowDiff) % av ned-aileronen
  function S.crowDiffWeight(st, role)
    local sg = WING_AIL[role]
    return L.round(-sg * S.rate(st, role, "ail", -sg) * (100 - st.adj.crowDiff) / 100)
  end

  ----------------------------------------------------------------------
  -- Kurver. Verdiene lagres «i kontrollens retning» (Termikk / Full crow / Liten
  -- først) og speilvendes når kontrollen er snudd i pilotprofilen.

  local function mirror(y, x)
    local ry, rx = {}, x and {} or nil
    for i = #y, 1, -1 do
      ry[#ry + 1] = y[i]
      if x then rx[#rx + 1] = -x[i] end
    end
    return ry, rx
  end

  local function curveDef(name, y, x, rev)
    y = L.copy(y)
    x = x and L.copy(x) or nil
    if rev then y, x = mirror(y, x) end
    return { name = name, type = x and 1 or 0, y = y, x = x, smooth = 0 }
  end

  function S.curveDefs(cfg, prof, st)
    local a = S.defaults(st)
    local d = {}
    local camRev = prof.camber and prof.camber.rev
    -- Rorets kurve over camber-signalet på CH20 (5 punkter, -100 .. +100):
    -- Termikk maks, Termikk min, nøytral, Speed min, Speed maks.
    for _, c in ipairs(W.channels(cfg, false)) do
      local k = a.camber[c.role]
      if CURVE_NAMES[c.role] then
        d[C[c.role]] = curveDef(CURVE_NAMES[c.role], { k.tMax, k.tMin, 0, k.sMin, k.sMax })
      end
    end
    -- Camber-signalet: i Termikk går kontrollen fra -50 (fram, min) til -100 (bak, maks),
    -- i Speed fra +50 til +100. Normal og Launch gir 0. Bytte av flymodus glir fra 0.
    if (cfg.camberMode or "split") == "full" then
      d[C.camT] = curveDef("CmF", { -100, 0, 100 }, nil, camRev)   -- hele kontrollen: Termikk .. Speed
    else
      d[C.camT] = curveDef("CmT", { -100, -75, -50 }, nil, camRev)
      d[C.camS] = curveDef("CmS", { 100, 75, 50 }, nil, camRev)
    end
    -- Ekstra differensial over camber-signalet: Termikk maks (-100) og min (-50), ellers 0
    -- (skrives alltid, så justeringen kan gå via 0 uten at alt skrives på nytt)
    d[C.camDiff] = curveDef("KDf", { a.camDiffMax, a.camDiffMin, 0, 0, 0 })
    -- Ail->Flap: CH19 er aileron ganger andelen i flymodusen. Kurven per flap gir ned- og
    -- opp-utslaget i % av flappens utslag den veien. Venstre flap går ned når CH19 er
    -- positiv, høyre når den er negativ.
    for role, sg in pairs(FLAPS) do
      local dn, up = a.afDown, a.afUp
      d[C[role == "flapL" and "ailFlapL" or "ailFlapR"]] =
        curveDef(role == "flapL" and "AFL" or "AFR", sg < 0 and { -up, 0, dn } or { -dn, 0, up })
    end
    local crowRev = prof.crow and prof.crow.rev
    local xs = { -100, xDead(), 100 }
    local ce = a.expo.crow or 0
    if ce == 0 then
      d[C.crow] = curveDef("Crw", { 100, 0, 0 }, xs, crowRev)
    else
      -- Expo på butterfly: 4 ekstra punkter mellom full crow og crow av. Negativ = mykt i starten.
      local xd, cx, cy = xDead(), {}, {}
      for _, t in ipairs({ 1, 0.75, 0.5, 0.25, 0 }) do
        cx[#cx + 1] = L.round(xd - t * (xd + 100))
        cy[#cy + 1] = L.round(100 * S.expo(t, -ce))
      end
      cx[#cx + 1], cy[#cy + 1] = 100, 0
      d[C.crow] = curveDef("Crw", cy, cx, crowRev)
    end
    d[C.crowRed] = curveDef("CrR", { a.crowRed, 100, 100 }, xs, crowRev)
    for _, cp in ipairs(S.calPairs(cfg)) do
      if calActive(st, cp.r.role) then d[C[cp.curve]] = curveDef(cp.name, S.calCurveY(st, cp.r.role)) end
    end
    d[C.eleComp] = curveDef("ECo", a.eleComp)   -- etter stikkas rå posisjon, som i læringen
    if cfg.motor then
      local y = {}
      for i, lv in ipairs(a.motor) do y[i] = -100 + 2 * lv end   -- -100 = motor av
      if motorStick(cfg, prof) then   -- stikka nede = av, oppe = maks, rett linje
        local m = a.stickMax or 100
        y = { -100, -100 + m, -100 + 2 * m }
      end
      d[C.motor] = curveDef("Mot", y, nil, not motorStick(cfg, prof) and prof.motor_pwr and prof.motor_pwr.rev)
    end
    return d
  end

  function S.writeCurve(cfg, prof, st, idx)
    local def = S.curveDefs(cfg, prof, st)[idx]
    if not def then return false end
    local ok, r = pcall(model.setCurve, idx, def)
    return ok and (r == nil or r == 0)
  end

  -- Differensial etter camber: grunnverdien fra steg 4 (snitt av venstre og høyre aileron),
  -- i % (100 - ned/opp). Ekstra differensial legges på i prosentpoeng av opp-utslaget.
  function S.baseDiff(st)
    local sum, n = 0, 0
    for _, role in ipairs({ "ailL", "ailR" }) do
      local sg = WING_AIL[role]
      local up, dn = S.rate(st, role, "ail", sg), S.rate(st, role, "ail", -sg)
      if up ~= 0 then sum = sum + 100 - 100 * dn / up; n = n + 1 end
    end
    return n > 0 and L.round(sum / n) or 40
  end

  function S.camDiffOn(st)
    local a = st.adj or {}
    return (a.camDiffMin or 0) ~= 0 or (a.camDiffMax or 0) ~= 0
  end

  -- Vekt for KDiff: kurven gir ekstra differensial i % av opp-utslaget, tatt fra ned-siden
  function S.camDiffWeight(st, role)
    local sg = WING_AIL[role]
    return L.round(-sg * S.rate(st, role, "ail", sg))
  end

  ----------------------------------------------------------------------
  -- Planen: alt som skal skrives, uten å røre modellen

  function S.plan(cfg, prof, st)
    local a = S.defaults(st)
    local p = { mixes = {}, ls = {}, fms = {}, sfs = {}, timers = {}, outputs = {}, errors = {}, notes = {} }
    local function err(t) p.errors[#p.errors + 1] = t end
    local function note(t) p.notes[#p.notes + 1] = t end
    local SRC = {}
    for k, n in pairs(SRC_NAMES) do
      SRC[k] = src(n)
      if not SRC[k] then err("Source not found: " .. MIX_NAMES[k]) end
    end
    local MAX = src({ "max", "MAX" })
    local ON = L.swIndex("ON")
    local fms = S.usedFMs(cfg, prof)
    local useFM = {}
    for _, f in ipairs(fms) do useFM[f] = true end
    p.fmList = fms
    local motFMs = S.motorFMs(cfg, prof)
    local motFM, motMask = {}, 0
    for _, f in ipairs(motFMs) do motFM[f] = true; motMask = motMask + 2 ^ f end

    local function add(ch, m)
      if not m.source then return end
      p.mixes[ch] = p.mixes[ch] or {}
      table.insert(p.mixes[ch], m)
    end

    local RAW = { ail = SRC.ail, ele = SRC.ele }   -- stikkene uten expo (flysperren)
    -- Expo: stikka går gjennom en virtuell kanal med expo, og alle mikserne bruker den kanalen.
    -- Bare når expo ikke er 0, så standardoppsettet ikke bruker flere mikser.
    for f, ch in pairs(EXPO_CH) do
      local e = a.expo[f] or 0
      if e ~= 0 and SRC[f] then
        add(ch, { name = "Expo", source = SRC[f], weight = 100, curveType = 1, curveValue = -e })
        p.outputs[ch] = "Exp" .. MIX_NAMES[f]
        SRC[f] = chSrc(ch)
      end
    end

    local crowC = prof.crow and L.ctrl(prof.crow.ctrl)
    local stick = motorStick(cfg, prof)
    if stick then
      p.stick = true
      note("Motor on the throttle stick, fully down = off. Motor on is a safety switch.")
    end
    local crowId = not stick and crowC and crowC.id or nil
    if not crowId and not isWing(cfg) and not stick and prof.crow and prof.crow.ctrl then err("Butterfly control not found. Crow and Landing left out.") end
    local camC = prof.camber and prof.camber.ctrl and L.ctrl(prof.camber.ctrl)
    local camId = camC and camC.id

    -- Trener, ny måte (trainer.lua, t.mode = "take"): eleven flyr når elevsignalet er der og
    -- lærerbryteren ikke står i lærerposisjon. Elevens brytere og skyvere (TR5-TR8) tar da over
    -- for lærerens i de samme funksjonene. Motoren er alltid hos læreren.
    local TRN = STD.trainer
    local function trainerMod()
      local T = W.T
      if not T then
        local c = loadScript("/SCRIPTS/F3X/trainer.lua")
        T = c and c()(L, STD, W, S)
        W.T = T
      end
      return T
    end
    local TS
    do
      local tr = st.trainer
      if tr and tr.on and tr.mode == "take" then
        local T = trainerMod()
        local trn = L.swIndex("Trn")
        local tsw = tr.ctrl and L.switchIndex(tr.ctrl, tr.pos)
        local lsw = L.lsSwitch(LS.trainer)
        if not (T and trn and tsw and lsw and FUNC_TRAINER) then
          note("Student signal (Trn) or teacher switch not found: trainer left out.")
          TS = { off = true }
        else
          p.ls[LS.trainer] = { func = LS_FUNC_AND, v1 = trn, v2 = -tsw, label = "Trener: elev flyr" }
          TS = { sa = lsw, map = {}, ls = TRN.lsFirst, ch = 1, sw = {} }
          -- Elevens brytere trenger L23-L42: ledige, eller skrevet her før
          local free = st.trnLs
          if not free then
            free = true
            for i = TRN.lsFirst, TRN.lsFirst + TRN.lsCount - 1 do
              local ok, l = pcall(model.getLogicalSwitch, i)
              if ok and l and l.func and l.func ~= (LS_FUNC_NONE or 0) then free = false end
            end
          end
          if not free then
            note("L" .. (TRN.lsFirst + 1) .. "-L" .. (TRN.lsFirst + TRN.lsCount) .. " are in use: the student gets only the sticks.")
          else
            for _, e in ipairs(T.extras(prof)) do
              local id = T.trnSource(e.tr)
              if e.ctrl == tr.ctrl then
                note("The teacher switch " .. e.label .. " is also in the pilot setup: it stays with the teacher.")
              elseif not id then
                note("Not found: TR" .. e.tr .. ": " .. e.label .. " stays with the teacher.")
              else
                TS.map[e.ctrl] = { id = id, kind = e.kind, label = e.label, tr = e.tr }
              end
            end
          end
        end
      end
    end
    -- Bryterposisjon for en funksjon: lærerens bryter, eller elevens når eleven flyr.
    -- Tre logiske brytere per posisjon: lærer OG ikke elev, elev (TR-kanalen) OG elev, ELLER.
    local function swFor(key, pos)
      local s = key and L.switchIndex(key, pos)
      local e = s and TS and TS.map and TS.map[key]
      if not (e and e.kind == "sw") then return s end
      local k = key .. pos
      if TS.sw[k] then return TS.sw[k] end
      if TS.ls + 2 > TRN.lsFirst + TRN.lsCount - 1 or (pos == 0 and not LS_FUNC_ANEG) then
        note(e.label .. " " .. L.POS[pos] .. ": no room, stays with the teacher.")
        return s
      end
      local a, b, c = TS.ls, TS.ls + 1, TS.ls + 2
      TS.ls = TS.ls + 3
      local name = e.label .. " " .. L.POS[pos]
      p.ls[a] = { func = LS_FUNC_AND, v1 = s, v2 = -TS.sa, label = "Teacher: " .. name }
      if pos == 1 then p.ls[b] = { func = LS_FUNC_VPOS, v1 = e.id, v2 = 50, ["and"] = TS.sa, label = "Student: " .. name }
      elseif pos == -1 then p.ls[b] = { func = LS_FUNC_VNEG, v1 = e.id, v2 = -50, ["and"] = TS.sa, label = "Student: " .. name }
      else p.ls[b] = { func = LS_FUNC_ANEG, v1 = e.id, v2 = 50, ["and"] = TS.sa, label = "Student: " .. name } end
      p.ls[c] = { func = LS_FUNC_OR, v1 = L.lsSwitch(a), v2 = L.lsSwitch(b), label = name }
      p.trnLs = true
      TS.sw[k] = L.lsSwitch(c)
      return TS.sw[k]
    end
    -- Skyver/pot for en funksjon: gjennom en virtuell kanal der elevens TR-kanal erstatter
    -- lærerens mens eleven flyr
    local function axisFor(key, id)
      local e = id and key and TS and TS.map and TS.map[key]
      if not (e and e.kind == "axis") then return id end
      local ch = TRN.ch[TS.ch]
      if not ch then note(e.label .. ": no room, stays with the teacher."); return id end
      TS.ch = TS.ch + 1
      add(ch, { name = "TrTch", source = id, weight = 100, carryTrim = false })
      add(ch, { name = "TrStud", source = e.id, weight = 100, switch = TS.sa, multiplex = 2, carryTrim = false })
      p.outputs[ch] = "Tr" .. e.label
      p.trnCh = p.trnCh or {}
      p.trnCh[ch] = true
      return chSrc(ch)
    end
    -- Skyveren bare der den brukes (Termikk/Speed), så det ikke skrives mikser som ikke trengs
    if not isWing(cfg) and (useFM[3] or useFM[4]) then camId = axisFor(prof.camber and prof.camber.ctrl, camId) end
    crowId = axisFor(prof.crow and prof.crow.ctrl, crowId)
    -- Differensial-trim per funksjon: ail (T3) og rud (T5, bare V-hale)
    local trimIds = {}
    local function diffTrim(f, pf)
      local t = pf and pf.trim
      if not t then return end
      trimIds[f] = L.trimSource(t)
      if not trimIds[f] then err("Trim not found: " .. t .. ". Differential trim left out.") end
    end
    diffTrim("ail", prof.difftrim)
    if cfg.tail == "V" then diffTrim("rud", prof.vdifftrim) end
    local landMask = useFM[1] and 2 or 0
    p.camDiff = (not isWing(cfg) and S.camDiffOn(st)) or nil
    local roles = W.channels(cfg, false)
    -- Flyvende vinge har bare elevons, sideror og motor: ingen butterfly, camber eller kikkflapp (Stig)
    local wing = isWing(cfg)
    local hasRole = {}
    for _, c in ipairs(roles) do hasRole[c.role] = true end

    -- Rorene
    for _, c in ipairs(roles) do
      local role, ch = c.role, c.ch
      local isAil, isFlap = WING_AIL[role] ~= nil, FLAPS[role] ~= nil
      local mainAil = role == "ailL" or role == "ailR"   -- tip-servoene får bare utslag, camber og crow
      -- Differensial med trim: endrer ned-siden. Står først fordi MULTIPLY ganger alt over.
      local df = S.DIFF[role]
      if df and trimIds[df] then
        local sDown = -sign(role, df)
        add(ch, { name = "Diff", source = SRC[df], weight = S.diffWeight(st, role),
          curveType = 2, curveValue = sDown > 0 and 1 or 2 })
        add(ch, { name = "DiffT", source = trimIds[df], weight = 100, multiplex = 1, carryTrim = false })
      end
      -- Utslag per side (steg 4): x>0 og x<0 hver for seg
      for _, f in ipairs(funcsOf(cfg, role)) do
        -- M-hale: trimmen på sideror (og balanseror) følger ikke med, så halvdelene har lik nøytral.
        -- Balanseror på 0 % bruker ingen mikser.
        local extra = MTAIL[role] and f[1] ~= "ele"
        local skip = extra and f[1] == "ail" and S.rate(st, role, "ail", 1) == 0 and S.rate(st, role, "ail", -1) == 0
        for _, sd in ipairs(skip and {} or { 1, -1 }) do
          local m = { name = MIX_NAMES[f[1]] .. (sd > 0 and "+" or "-"), source = SRC[f[1]],
            weight = f[2] * S.rate(st, role, f[1], sd), curveType = 2, curveValue = sd > 0 and 1 or 2 }
          if extra then m.carryTrim = false end
          add(ch, m)
        end
      end
      -- Flaps følger aileron (per flymodus, via virtuell kanal)
      if isFlap then add(ch, { name = "AilFlp", source = chSrc(VCH.ailFlap), weight = 100 * FLAPS[role],
        curveType = 3, curveValue = C[role == "flapL" and "ailFlapL" or "ailFlapR"] + 1 }) end
      -- Differensial ved crow: mindre ned-aileron jo mer crow (aileron x crow ligger i CH21)
      if mainAil and crowId and not wing and a.crowDiff ~= 100 then
        local sDown = -WING_AIL[role]
        add(ch, { name = "CDiff", source = chSrc(VCH.crowDiff), curveType = 2, curveValue = sDown > 0 and 1 or 2,
          weight = S.crowDiffWeight(st, role) })
        p.crowDiff = true
      end
      -- Differensial etter camber: mindre ned-aileron jo mer camber i Termikk (CH25)
      if mainAil and p.camDiff then
        add(ch, { name = "KDiff", source = chSrc(VCH.camDiff), curveType = 2,
          curveValue = -WING_AIL[role] > 0 and 1 or 2, weight = S.camDiffWeight(st, role) })
      end
      -- Mindre aileron ved crow: ganger aileron-delen over (for flaps gjøres det i CH19)
      if mainAil and crowId and not wing then
        add(ch, { name = "CrowR", source = crowId, weight = 100, multiplex = 1, curveType = 3,
          curveValue = C.crowRed + 1, carryTrim = false })
      end
      -- Camber fra CH20 gjennom rorets 3-punkts kurve (Termikk, Midt, Speed), av i Landing
      if (isAil or isFlap) and not wing then
        local slow = isFlap and V.flapSlow or 0
        add(ch, { name = "Camb", source = chSrc(VCH.camber), weight = 100, curveType = 3, curveValue = C[role] + 1,
          flightModes = landMask, speedUp = slow, speedDown = slow })
      end
      -- Butterfly: flaps ned, ailerons opp. Uten Slow, så flaps følger stikka i takt med ailerons og EKomp.
      if (isAil or isFlap) and crowId and not wing then
        add(ch, { name = "Crow", source = crowId, weight = (isFlap and -1 or 1) * a.crow[role],
          curveType = 3, curveValue = C.crow + 1, carryTrim = false })
      end
      -- Kikkflapp (virtuell kanal, negativ = ned) med andel per ror. Ailerons bare med andel,
      -- slik at det største oppsettet (6 servoer, V-hale, alle FM) holder seg under 64 mikser.
      if isFlap or (mainAil and not wing and a.snapShare[role] ~= 0) then
        add(ch, { name = "Snap", source = chSrc(VCH.snap), weight = a.snapShare[role] })
      end
      -- Høyderor: kompensasjon for crow (læres i meny 6) og for motor
      if isElev(cfg, role) then
        if crowId and not wing then add(ch, { name = "EleCmp", source = crowId, weight = 100, curveType = 3,
          curveValue = C.eleComp + 1, carryTrim = false }) end
        if cfg.motor then
          local h = L.round(a.motorEle / 2)
          add(ch, { name = "MotEle", source = chSrc(STD.ch.motor), weight = h, offset = h })
        end
      end
      if RUD_SIGN[role] then add(ch, { name = "AilRud", source = chSrc(VCH.ailRud), weight = 100 * RUD_SIGN[role] }) end
    end

    -- Virtuelle kanaler: én mix per flymodus
    local function perFM(ch, base, id, vals, ct, cv, skip)
      for _, fm in ipairs(fms) do
        -- FM0-mixen gjelder også i motor-FM-ene
        if not (skip and skip[fm]) then add(ch, { name = base .. fm, source = id, weight = vals[fm] or 0,
          flightModes = only(fm) - (fm == 0 and motMask or 0),
          curveType = ct, curveValue = cv }) end
      end
    end
    if not wing then perFM(VCH.snap, "Snap", SRC.ele, a.snap, 2, 2, S.SNAP_SKIP) end   -- bare høyderor opp (x<0), ikke i Landing
    if p.crowDiff then
      add(VCH.crowDiff, { name = "CDAil", source = SRC.ail, weight = 100 })
      add(VCH.crowDiff, { name = "CDCrow", source = crowId, weight = 100, multiplex = 1, curveType = 3,
        curveValue = C.crow + 1, carryTrim = false })
      p.outputs[VCH.crowDiff] = "CrDiff"
    end
    if p.camDiff then
      add(VCH.camDiff, { name = "KDAil", source = SRC.ail, weight = 100 })
      add(VCH.camDiff, { name = "KDKamb", source = chSrc(VCH.camber), weight = 100, multiplex = 1, curveType = 3,
        curveValue = C.camDiff + 1, carryTrim = false })
      p.outputs[VCH.camDiff] = "KDiff"
    end
    if not wing then p.outputs[VCH.snap] = "Snap" end
    if #S.rudRoles(cfg) > 0 then
      perFM(VCH.ailRud, "ARud", SRC.ail, a.ailRud)
      p.outputs[VCH.ailRud] = "AilRud"
    end
    if hasRole.flapL then
      perFM(VCH.ailFlap, "AFlp", SRC.ail, a.afFM)
      if crowId then   -- mindre aileron-følging ved crow, felles for begge flaps
        add(VCH.ailFlap, { name = "CrowR", source = crowId, weight = 100, multiplex = 1, curveType = 3,
          curveValue = C.crowRed + 1, carryTrim = false })
      end
      p.outputs[VCH.ailFlap] = "AilFlp"
    end
    -- Camber-signal (-100 Termikk .. +100 Speed). «split»: kontrollen er bare Termikk-slider i
    -- Termikk og bare Speed-slider i Speed, ellers nøytral. Uten kontroll: fast Termikk/Speed per FM.
    local camMode = cfg.camberMode or "split"
    if wing then   -- ingen camber
    elseif camId and camMode == "full" then
      add(VCH.camber, { name = "Camb", source = camId, weight = 100, curveType = 3, curveValue = C.camT + 1,
        carryTrim = false })
    elseif camId then
      if useFM[4] then add(VCH.camber, { name = "CambT", source = camId, weight = 100, curveType = 3,
        curveValue = C.camT + 1, flightModes = only(4), carryTrim = false }) end
      if useFM[3] then add(VCH.camber, { name = "CambS", source = camId, weight = 100, curveType = 3,
        curveValue = C.camS + 1, flightModes = only(3), carryTrim = false }) end
    else
      -- Uten kontroll: fast maks camber i flymodusen
      if useFM[4] then add(VCH.camber, { name = "CambT", source = MAX, weight = -100, flightModes = only(4) }) end
      if useFM[3] then add(VCH.camber, { name = "CambS", source = MAX, weight = 100, flightModes = only(3) }) end
    end
    if not wing then p.outputs[VCH.camber] = "Camb" end

    -- Logiske brytere
    local function sw(i) return L.lsSwitch(i) end
    if useFM[1] then
      local la = prof.landing
      if la.auto then
        if crowId then
          local xd = xDead()
          local e = L.round(xd - V.landingCrow * (xd + 100) / 100)
          if prof.crow.rev then p.ls[LS.landing] = { func = LS_FUNC_VPOS, v1 = crowId, v2 = -e, label = "Landing: crow" }
          else p.ls[LS.landing] = { func = LS_FUNC_VNEG, v1 = crowId, v2 = e, label = "Landing: crow" } end
        end
      elseif la.ctrl and la.pos then
        local s = swFor(la.ctrl, la.pos)
        if s then p.ls[LS.landing] = { func = LS_FUNC_OR, v1 = s, v2 = s, label = "Landing: switch" }
        else err("Landing switch not found.") end
      end
    end
    local l1, l2, l3, l4, l5 = sw(LS.landing), sw(LS.motorOn), sw(LS.landMotor), sw(LS.lock), sw(LS.motorRun)
    if not (l1 and l2 and l3 and l4 and l5) then err("Logical switches (L1-L5) not found.") end
    local motorOk = false
    if cfg.motor then
      local on = prof.motor_on
      local onSw = on and on.ctrl and on.pos and L.switchIndex(on.ctrl, on.pos)
      local thr = stick and L.ctrl("thr")
      local pwOk = not (prof.motor_pwr and prof.motor_pwr.none)
      if stick and not (thr and thr.id) then err("Throttle stick not found. The motor is always OFF.")
      elseif not stick and not pwOk then err("Motor power is not chosen in pilot setup. The motor is always OFF.")
      elseif onSw and l1 and l2 and l3 and l4 and l5 then
        motorOk = true
        p.ls[LS.motorOn] = { func = LS_FUNC_OR, v1 = onSw, v2 = onSw, label = "Motor switch on" }
        if stick then
          -- Stikka må ha vært helt nede etter at sikkerhetsbryteren ble satt på, ellers går ikke motoren.
          -- L3 stikka nede med bryteren på -> L4 klar (til bryteren settes av) -> L8 klar OG bryteren på
          p.ls[LS.landMotor] = { func = LS_FUNC_VNEG, v1 = thr.id, v2 = V.stickLow, ["and"] = l2, label = "Throttle down" }
        elseif p.ls[LS.landing] then
          p.ls[LS.landMotor] = { func = LS_FUNC_AND, v1 = l1, v2 = l2, label = "Landing with motor on" }
        end
        -- Sperre: settes av Landing med motor på, nullstilles når motorbryteren settes av
        p.ls[LS.lock] = { func = LS_FUNC_STICKY, v1 = l3, v2 = -l2, label = stick and "Motor ready" or "Motor lock" }
        if stick then
          p.ls[LS.mot1] = { func = LS_FUNC_AND, v1 = l2, v2 = l4, label = "Motor allowed" }
          p.ls[LS.motorRun] = { func = LS_FUNC_VPOS, v1 = thr.id, v2 = V.stickRun, ["and"] = sw(LS.mot1), label = "Motor runs" }
        else
          p.ls[LS.motorRun] = { func = LS_FUNC_AND, v1 = l2, v2 = -l4, label = "Motor allowed" }
        end
        -- Flysperre: farlige menyer sperres når motorbryteren har vært på, til aileron og
        -- høyderor har vært i ro i quietSec med motorbryteren av (flyet står på bakken)
        local la, le, lq = sw(LS.ailAct), sw(LS.eleAct), sw(LS.quiet)
        if la and le and lq and RAW.ail and RAW.ele and LS_FUNC_APOS then
          p.ls[LS.ailAct] = { func = LS_FUNC_APOS, v1 = RAW.ail, v2 = V.quietPct, label = "Aileron in use" }
          p.ls[LS.eleAct] = { func = LS_FUNC_APOS, v1 = RAW.ele, v2 = V.quietPct, label = "Elevator in use" }
          p.ls[LS.quiet] = { func = LS_FUNC_AND, v1 = -la, v2 = -le, ["and"] = -l2, delay = V.quietSec * 10,
            label = "Sticks still " .. V.quietSec .. " s" }
          p.ls[LS.flyLock] = { func = LS_FUNC_STICKY, v1 = l2, v2 = lq, label = "Flight lock" }
        else
          note("Flight lock not set up (sticks or L15-L18 not found).")
        end
        -- Motor-FM per motortrinn (3-pos bryter): motor tillatt OG bryterposisjon
        if #motFMs == 3 then
          local pr = prof.motor_pwr
          for i, key in ipairs({ "mot1", "mot2", "mot3" }) do
            local s = L.switchIndex(pr.ctrl, (i - 2) * (pr.rev and -1 or 1))
            if s then p.ls[LS[key]] = { func = LS_FUNC_AND, v1 = l5, v2 = s, label = "Motor-FM " .. i }
            else err("Switch position not found for motor step " .. i .. ".") end
          end
        end
      else
        err("Motor: motor switch not found. The motor stays OFF.")
      end
    end

    -- Motor: alltid av, og erstattes av motorkraft (kurve) når motoren er tillatt
    if cfg.motor then
      local mch = STD.ch.motor
      add(mch, { name = "MotOff", source = MAX, weight = -100 })
      if motorOk then
        local pw = stick and L.ctrl("thr") or prof.motor_pwr and prof.motor_pwr.ctrl and L.ctrl(prof.motor_pwr.ctrl)
        add(mch, { name = "Motor", source = (pw and pw.id) or MAX, weight = 100, curveType = 3,
          curveValue = C.motor + 1, switch = stick and sw(LS.mot1) or l5, multiplex = 2, carryTrim = false,
          speedUp = V.motorUp, speedDown = V.motorDown })
      end
    end

    -- Ekstra av/på-kanal (f.eks. VifFly2): av (-100 %), på (+100 %) i valgt bryterposisjon
    local ax = prof.aux
    if ax and ax.ctrl and ax.pos and STD.ch.aux then
      local s = swFor(ax.ctrl, ax.pos)
      if s then
        add(STD.ch.aux, { name = "AuxAv", source = MAX, weight = -100 })
        add(STD.ch.aux, { name = "AuxOn", source = MAX, weight = 100, switch = s, multiplex = 2 })
      else
        note("Extra on/off channel switch not found: CH" .. STD.ch.aux .. " not set up.")
      end
    end

    -- Flymoduser: fast nummer, egen høyderorstrim og aileron-diff-trim (T3) i hver modus.
    -- trimsModes har nøkkel 1-6 (Rud, Ele, Thr, Ail, T5, T6), sjekket med RM Diagnose.
    local ti = trimIds.ail and L.trimIndex(prof.difftrim.trim)
    local vti = trimIds.rud and L.trimIndex(prof.vdifftrim.trim)
    local GUARD = { [2] = LS.launchG, [3] = LS.speedG, [4] = LS.thermalG }
    p.fmNames = {}
    for _, f in ipairs(STD.fms) do
      local trims = { [2] = 2 * f.fm }
      if ti then trims[ti + 1] = 2 * f.fm end
      if vti then trims[vti + 1] = 0 end   -- V-hale-differensial (T5): felles, følger Normal i alle FM
      if f.fm == 0 then
        local fi, fo = S.fadeFor(st, 0)
        p.fms[0] = { name = f.name, fadeIn = fi, fadeOut = fo, trimsModes = trims }
        p.fmNames[#p.fmNames + 1] = f.name
      elseif useFM[f.fm] then
        local s
        if f.fm == 1 then s = l1 else
          local pa = prof[f.key]
          s = swFor(pa.ctrl, pa.pos)
          -- Mens motoren går, skal motor-FM vinne: glidefly-FM bare når motoren står
          if s and motorOk and GUARD[f.fm] then
            p.ls[GUARD[f.fm]] = { func = LS_FUNC_AND, v1 = s, v2 = -l5, label = f.name .. " (motor off)" }
            s = sw(GUARD[f.fm])
          end
        end
        if not s then err("Switch not found for " .. f.name .. ".") end
        local fi, fo = S.fadeFor(st, f.fm)
        p.fms[f.fm] = { name = f.name, switch = s or 0, fadeIn = fi, fadeOut = fo, trimsModes = trims }
        p.fmNames[#p.fmNames + 1] = f.name
      elseif motorOk and motFM[f.fm] then
        -- Egen høyderorstrim per motortrinn, diff-, side- og aileron-trim som Normal
        local s = #motFMs == 1 and l5 or sw(LS["mot" .. f.motor])
        if ti then trims[ti + 1] = 0 end
        trims[1], trims[4] = 0, 0
        local name = #motFMs == 1 and "Motor" or f.name
        local fi, fo = S.fadeFor(st, f.fm)
        p.fms[f.fm] = { name = name, switch = s or 0, fadeIn = fi, fadeOut = fo, trimsModes = trims }
        p.fmNames[#p.fmNames + 1] = name
      else
        p.fms[f.fm] = { name = "", switch = 0 }
      end
    end

    -- Spesialfunksjoner
    local function sf(t) p.sfs[#p.sfs + 1] = t end
    if motorOk and not stick then
      sf({ switch = l4, func = FUNC_OVERRIDE_CHANNEL, param = STD.ch.motor - 1, value = -100,
        label = "Motor lock: CH" .. STD.ch.motor .. " -100 %" })
    end
    for _, f in ipairs(STD.fms) do
      if useFM[f.fm] then
        local s = L.fmSwitch(f.fm)
        if s then sf({ switch = s, func = FUNC_PLAY_TRACK, name = f.sound, repetition = f.repeat_s or 0,
          label = "Callout: " .. f.name .. (f.repeat_s and (" (every " .. f.repeat_s .. " s)") or "") })
        else note("Switch not found for FM" .. f.fm .. ": no callout for " .. f.name .. ".") end
      end
    end
    if motorOk then
      sf({ switch = l2, func = FUNC_PLAY_TRACK, name = "motpaa", repetition = 0, label = "Callout: Motor on" })
      sf({ switch = -l2, func = FUNC_PLAY_TRACK, name = "motav", repetition = 0, label = "Callout: Motor off" })
      if not stick then sf({ switch = l4, func = FUNC_PLAY_TRACK, name = "motstp", repetition = 0, label = "Callout: Motor stop" }) end
    end
    local vol = prof.volume and prof.volume.ctrl and L.ctrl(prof.volume.ctrl)
    if vol and vol.id and ON then sf({ switch = ON, func = FUNC_VOLUME, value = vol.id, label = "Volume: " .. vol.label }) end
    local volAt = #p.sfs
    local va = prof.vario
    if va and va.ctrl and va.pos then
      local s = swFor(va.ctrl, va.pos)
      if s then sf({ switch = s, func = FUNC_VARIO, label = "Vario" }) end
    end
    if ON then sf({ switch = ON, func = FUNC_LOGS, value = V.logInterval, label = "Logging to SD" }) end

    -- Trener (trainer.lua): elev har stikkene mens lærerbryteren er på og elevsignalet er der
    local tr = st.trainer
    if tr and tr.on and TS then
      -- Ny måte: eleven flyr når signalet er der. Er Throttle motor, blir stikka hos læreren.
      if not TS.off then
        local t2 = tr
        if stick and tr.sticks and tr.sticks.thr then
          t2 = L.copy(tr)
          t2.sticks = L.copy(tr.sticks)
          t2.sticks.thr = false
          note("Throttle runs the motor: it stays with the teacher.")
        end
        trainerMod().planSfs(t2, TS.sa, sf, note)
      end
    elseif tr and tr.on then
      local T = trainerMod()
      local tsw = tr.ctrl and L.switchIndex(tr.ctrl, tr.pos)
      local trn = L.swIndex("Trn")
      local lsw = sw(LS.trainer)
      if not T or not tsw then
        note("Teacher switch not found: trainer left out.")
      else
        if trn and lsw then
          p.ls[LS.trainer] = { func = LS_FUNC_AND, v1 = tsw, v2 = trn, label = "Trener: elev flyr" }
          tsw = lsw
        end
        T.planSfs(tr, tsw, sf, note)
      end
    end

    -- Alarmer (lagt inn fra sjekklisten når telemetrien er oppdaget)
    if st.alarms then
      local lq = L.findSource({ "RQly" })
      local bt = L.findSource({ "RxBt" })
      local lq_s, bt_s = sw(LS.lq), sw(LS.rxbt)
      if lq and lq_s then
        p.ls[LS.lq] = { func = LS_FUNC_VNEG, v1 = lq, v2 = V.lqWarn, label = "Weak signal" }
        sf({ switch = lq_s, func = FUNC_PLAY_TRACK, name = "signal", repetition = 10, label = "Callout: Signal" })
      end
      if bt and bt_s then
        p.ls[LS.rxbt] = { func = LS_FUNC_VNEG, v1 = bt, v2 = V.rxbtWarn, label = "Low RX voltage" }
        sf({ switch = bt_s, func = FUNC_PLAY_TRACK, name = "batlav", repetition = 10, label = "Callout: Battery" })
      end
      if not lq and not bt then note("No telemetry found (RQly/RxBt): alarms left out.") end
    end

    -- Alarmer har full lyd uansett volumpot: en volumfunksjon med MAX rett etter poten (den siste
    -- aktive gjelder). st.loud settes når brukeren selv skriver modellen (5 eller «Legg inn alarmer»),
    -- så modeller fra før endres ikke av en automatisk skriving.
    if st.loud and vol and vol.id and ON and MAX then
      local n = 0
      local function loud(i)
        local s = sw(i)
        if not s then return end
        n = n + 1
        table.insert(p.sfs, volAt + n, { switch = s, func = FUNC_VOLUME, value = MAX, label = "Full volume: " .. p.ls[i].label })
      end
      local a, b = p.ls[LS.lq] and LS.lq, p.ls[LS.rxbt] and LS.rxbt
      if a then loud(a) end
      if b then loud(b) end
      if a or b then   -- alarmen snakkes ferdig selv om signalet er tilbake med en gang
        p.ls[LS.alarmHold] = { func = LS_FUNC_OR, v1 = sw(a or b), v2 = sw(b or a), duration = V.alarmHold, label = "Alarm" }
        loud(LS.alarmHold)
      end
      local tele = L.swIndex("Tele")
      if tele and LS_FUNC_EDGE then   -- v2 = -129 er 0,0 s i EdgeTX: slår til når telemetrien blir borte
        p.ls[LS.lostTele] = { func = LS_FUNC_EDGE, v1 = tele, v2 = -129, v3 = 0, duration = V.lostHold, label = "Telemetry lost" }
        loud(LS.lostTele)
      end
      local tx, gs = src({ "tx-voltage" }), getGeneralSettings and getGeneralSettings()
      if tx and gs and gs.battWarn then   -- 0,1 V, samme grense som radioens egen alarm
        p.ls[LS.txBat] = { func = LS_FUNC_VNEG, v1 = tx, v2 = L.round(gs.battWarn * 10) + 1, label = "Radio battery low" }
        loud(LS.txBat)
      end
      if motorOk and not stick and setStickySwitch then   -- settes av flyskjermen, nullstilles av motorbryteren
        p.ls[LS.motorNag] = { func = LS_FUNC_STICKY, v1 = 0, v2 = -l2, label = "Motor over time" }
        loud(LS.motorNag)
      end
    end

    -- Timere: flytid fra første motorstart, motortid mens motoren går. Uten pip og stemme:
    -- flyskjermen (flight.lua) leser timerne og gir nedtellingen.
    if motorOk then
      p.timers[0] = { name = "Flight time", mode = 2, switch = stick and l5 or l2, start = 0, minuteBeep = false, countdownBeep = 0, persistent = 0 }
      p.timers[1] = { name = "Motor", mode = 1, switch = l5, start = 0, minuteBeep = false, countdownBeep = 0, persistent = 0 }
    end

    p.curves = S.curveDefs(cfg, prof, st)
    local n = 0
    for _, list in pairs(p.mixes) do n = n + #list end
    if n > STD.maxMixes and p.crowDiff then   -- største oppsett: dropp differensial ved crow
      p.mixes[VCH.crowDiff] = nil
      for ch, list in pairs(p.mixes) do
        for i = #list, 1, -1 do if list[i].name == "CDiff" then table.remove(list, i) end end
      end
      p.crowDiff = nil
      err("Too many mixes: differential at crow left out.")
      n = 0
      for _, list in pairs(p.mixes) do n = n + #list end
    end
    if n > STD.maxMixes and p.camDiff then   -- deretter differensial etter camber
      p.mixes[VCH.camDiff] = nil
      for ch, list in pairs(p.mixes) do
        for i = #list, 1, -1 do if list[i].name == "KDiff" then table.remove(list, i) end end
      end
      p.camDiff = nil
      err("Too many mixes: differential by camber left out.")
      n = 0
      for _, list in pairs(p.mixes) do n = n + #list end
    end
    p.mixCount = n
    return p
  end

  ----------------------------------------------------------------------
  -- Skriv planen til modellen

  -- Kanaler veiviseren eier: standardkanalene og de virtuelle
  -- Kanaler veiviseren eier: standardkanalene og de virtuelle, og kanalene den skrev til
  -- sist (er et ror flyttet, ryddes den gamle kanalen). Ekstra av/på-kanal eies bare
  -- når veiviseren skriver den, ellers står pilotens egne mikser der i fred.
  local function ownedChannels(st, p)
    local t = {}
    for k, ch in pairs(STD.ch) do
      if k ~= "aux" or (p and p.mixes[ch]) then t[ch] = true end
    end
    for _, ch in pairs(VCH) do t[ch] = true end
    -- Trenerens skyvere (CH26-29): når de skrives nå eller ble skrevet før
    for _, ch in ipairs(STD.trainer.ch) do
      if (p and p.trnCh and p.trnCh[ch]) or (st and st.trnCh and st.trnCh[ch]) then t[ch] = true end
    end
    local aux = st and st.auxCh
    for _, ch in ipairs((st and st.ownedCh) or {}) do
      -- Høyre høyderor (M-hale) skrev veiviseren selv, også når kanalen nå er ekstra av/på igjen
      if ch ~= STD.ch.aux or aux == ch or ch == st.elevRCh then t[ch] = true end
    end
    return t
  end

  local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

  function S.write(p, st)
    local rep, bad = {}, 0
    local function fail(t) rep[#rep + 1] = "! " .. t; bad = bad + 1 end
    -- Hvordan modellen er skrevet (flyskjermen). Ny motorstyring: failsafe må settes og testes på nytt
    local function stickState()
      local was = st.motStick == true or (st.cfg ~= nil and st.cfg.motorCtl == "stick")
      if was ~= (p.stick == true) then
        if st.check then st.check.failsafe, st.check.swwarn = nil, nil end
        st.fsSaved = nil
      end
      st.motStick = p.stick
    end
    local owned = ownedChannels(st, p)
    local oldCh, oldAux, oldER = st.ownedCh or {}, st.auxCh, st.elevRCh
    st.elevRCh = STD.ch.elevR
    st.ownedCh = {}
    for k, ch in pairs(STD.ch) do
      if k ~= "aux" or p.mixes[ch] then st.ownedCh[#st.ownedCh + 1] = ch end
    end
    st.auxCh = (STD.ch.aux and p.mixes[STD.ch.aux]) and STD.ch.aux or nil

    -- Mikser: sjekk plassen først
    local others = 0
    for ch = 1, 32 do
      if not owned[ch] then others = others + model.getMixesCount(ch - 1) end
    end
    if others + p.mixCount > STD.maxMixes then
      fail("Too many mixes (" .. (others + p.mixCount) .. " > " .. STD.maxMixes .. "). Nothing written.")
      return rep, bad, 0
    end

    stickState()
    for idx, c in pairs(p.curves) do
      local ok, r = pcall(model.setCurve, idx, c)
      if not ok or (r ~= nil and r ~= 0) then fail("Curve " .. (idx + 1) .. " " .. c.name .. ": " .. tostring(r)) end
    end
    rep[#rep + 1] = "Curves: " .. count(p.curves)

    for ch in pairs(owned) do
      local idx = ch - 1
      while model.getMixesCount(idx) > 0 do model.deleteMix(idx, 0) end
    end
    local written = 0
    for ch, list in pairs(p.mixes) do
      for i, m in ipairs(list) do
        local ok, e = pcall(model.insertMix, ch - 1, i - 1, m)
        if ok then written = written + 1 else fail("Mix " .. m.name .. " CH" .. ch .. ": " .. tostring(e)) end
      end
    end
    -- Kanaler som et ror er flyttet bort fra: navn og grenser tilbake til standard,
    -- så det ikke står to «Ail V» eller motorgrensene på en tom kanal
    local inUse = {}
    for k, ch in pairs(STD.ch) do if k ~= "aux" or p.mixes[ch] then inUse[ch] = true end end
    for _, ch in pairs(VCH) do inUse[ch] = true end
    for _, ch in ipairs(oldCh) do
      if not inUse[ch] and ch == oldAux then L.setOutput(ch - 1, { name = "" })   -- grensene er pilotens
      elseif not inUse[ch] and ch ~= STD.ch.aux then
        L.setOutput(ch - 1, { name = "", min = -1000, max = 1000, offset = 0, ppmCenter = 0, revert = 0 })
      end
    end
    -- Fra M-hale: kanalen til høyre høyderor er ekstra av/på igjen, uten rorets grenser og kurve
    if oldER and oldER ~= STD.ch.elevR and oldER == STD.ch.aux then
      L.setOutput(oldER - 1, { name = "", min = -1000, max = 1000, offset = 0, ppmCenter = 0, revert = 0 })
    end
    for _, c in ipairs(W.channels(st.cfg, true)) do L.setOutput(c.ch - 1, { name = c.name }) end
    for ch, name in pairs(p.outputs) do L.setOutput(ch - 1, { name = name }) end
    if st.auxCh then L.setOutput(st.auxCh - 1, { name = STD.names.aux }) end
    for ch in pairs(st.trnCh or {}) do
      if not (p.trnCh and p.trnCh[ch]) then L.setOutput(ch - 1, { name = "" }) end
    end
    st.trnCh = p.trnCh
    for _, cp in ipairs(S.calPairs(st.cfg)) do S.calOutput(st, cp) end
    -- Bytte til eller fra M-hale: kurven for høyre haleror skal ikke bli hengende på en annen kanal
    if STD.ch.elevR or oldER then
      local keep = {}
      for _, cp in ipairs(S.calPairs(st.cfg)) do keep[cp.r.ch] = true end
      local function drop(ch)
        local o = not keep[ch] and model.getOutput(ch - 1)
        if o and o.curve == C.calVR then L.setOutput(ch - 1, { curve = -1 }) end
      end
      for _, c in ipairs(W.channels(st.cfg, false)) do drop(c.ch) end
      if oldER then drop(oldER) end
    end
    if st.cfg.motor then   -- motor av 1003 µs, full 1998 µs
      L.setOutput(STD.ch.motor - 1, { min = V.motorMin, max = V.motorMax, ppmCenter = 0 })
    end
    rep[#rep + 1] = "Mixes: " .. written
    if written > 0 then W.markWritten() end

    -- Logiske brytere (felt som utelates nullstilles av EdgeTX, så alle tas med)
    for _, i in pairs(LS) do
      local t = p.ls[i]
      local v = t and { func = t.func, v1 = t.v1, v2 = t.v2, v3 = t.v3 or 0, ["and"] = t["and"] or 0, delay = t.delay or 0,
        duration = t.duration or 0 }
        or { func = LS_FUNC_NONE or 0, v1 = 0, v2 = 0, v3 = 0, ["and"] = 0, delay = 0, duration = 0 }
      local ok, e = true, nil
      if i < STD.loudFirst or st.loud then ok, e = pcall(model.setLogicalSwitch, i, v) end
      if not ok then fail("L" .. (i + 1) .. ": " .. tostring(e)) end
    end
    -- Trenerens brytere (L23-L42): bare på modeller der de skrives nå eller ble skrevet før
    if p.trnLs or st.trnLs then
      for i = STD.trainer.lsFirst, STD.trainer.lsFirst + STD.trainer.lsCount - 1 do
        local t = p.ls[i]
        local v = t and { func = t.func, v1 = t.v1, v2 = t.v2, v3 = t.v3 or 0, ["and"] = t["and"] or 0, delay = t.delay or 0,
          duration = t.duration or 0 }
          or { func = LS_FUNC_NONE or 0, v1 = 0, v2 = 0, v3 = 0, ["and"] = 0, delay = 0, duration = 0 }
        local ok, e = pcall(model.setLogicalSwitch, i, v)
        if not ok then fail("L" .. (i + 1) .. ": " .. tostring(e)) end
      end
    end
    st.trnLs = p.trnLs or nil
    rep[#rep + 1] = "Logical switches: " .. count(p.ls)

    if model.setFlightMode then
      for fm, t in pairs(p.fms) do
        local ok, e = pcall(model.setFlightMode, fm, t)
        if not ok or (e ~= nil and e ~= 0) then fail("FM" .. fm .. ": " .. tostring(e)) end
      end
      rep[#rep + 1] = "Flight modes: " .. #p.fmNames
    else
      fail("model.setFlightMode is missing: set the flight modes by hand.")
    end

    -- Bare feltene funksjonen bruker: lydfilnavnet deler minne med value/mode/param,
    -- så value = 0 etter navnet kutter det («normal» ble «no» i RM Diagnose).
    for i, t in ipairs(p.sfs) do
      local v = { switch = t.switch, func = t.func, active = 1 }
      if t.name then v.name = t.name; v.repetition = t.repetition or 0
      else v.value = t.value; v.param = t.param end
      local ok, e = pcall(model.setCustomFunction, i - 1, v)
      if not ok then fail("SF" .. i .. ": " .. tostring(e)) end
    end
    for i = #p.sfs, (st.sfCount or 0) - 1 do   -- fjern gamle som ikke trengs lenger
      pcall(model.setCustomFunction, i, { switch = 0, func = 0, active = 0 })
    end
    st.sfCount = #p.sfs
    rep[#rep + 1] = "Special functions: " .. #p.sfs

    for i, t in pairs(p.timers) do
      local ok, e = pcall(model.setTimer, i, t)
      if not ok then fail("Timer " .. (i + 1) .. ": " .. tostring(e)) end
    end
    rep[#rep + 1] = "Timers: " .. count(p.timers)
    return rep, bad, written
  end

  ----------------------------------------------------------------------
  -- Endringer fra justeringsmenyen, skrevet direkte (uten å skrive alt på nytt)

  function S.applyCamber(st, prof, role)
    return S.writeCurve(st.cfg, prof, st, C[role])
  end

  -- Høyre ror: utgangskurven på kanalen, eller ingen kurve når alle rettelsene er 0.
  -- EdgeTX Lua: output.curve er 0-basert kurveindeks, -1 = ingen (lagres som curve + 1).
  function S.calOutput(st, cp)
    L.setOutput(cp.r.ch - 1, { curve = calActive(st, cp.r.role) and C[cp.curve] or -1 })
  end

  function S.applyCal(st, prof, cp)
    local ok = true
    if calActive(st, cp.r.role) then ok = S.writeCurve(st.cfg, prof, st, C[cp.curve]) end
    S.calOutput(st, cp)
    return ok
  end

  function S.applyCrow(st, role)
    return L.setMix(STD.ch[role], "Crow", { weight = (FLAPS[role] and -1 or 1) * st.adj.crow[role] })
  end

  function S.applyPerFM(st, kind, fm)
    local base = ({ snap = "Snap", ailRud = "ARud", afFM = "AFlp" })[kind]
    local ch = ({ snap = VCH.snap, ailRud = VCH.ailRud, afFM = VCH.ailFlap })[kind]
    return L.setMix(ch, base .. fm, { weight = st.adj[kind][fm] or 0 })
  end

  -- Ail->Flap ned og opp: de to kurvene
  function S.applyAilFlap(st, prof)
    local a = S.writeCurve(st.cfg, prof, st, C.ailFlapL)
    local b = S.writeCurve(st.cfg, prof, st, C.ailFlapR)
    return a and b
  end

  -- Expo: f = ail, ele, rud eller crow. Finnes ikke expo-kanalen ennå, skrives alt på nytt.
  function S.applyExpo(st, prof, f)
    local e = st.adj.expo[f] or 0
    if f == "crow" then return S.writeCurve(st.cfg, prof, st, C.crow) end
    if not L.setMix(EXPO_CH[f], "Expo", { curveValue = -e }) and e ~= 0 then
      S.write(S.plan(st.cfg, prof, st), st)
    end
    return true
  end

  -- Trimområdet for differensial-trimmen: kind = "ail" eller "rud" (V-hale)
  function S.applyDiff(st, prof, kind)
    local ok = true
    for role, f in pairs(S.DIFF) do
      if f == kind and STD.ch[role] and not L.setMix(STD.ch[role], "Diff", { weight = S.diffWeight(st, role) }) then
        ok = false
      end
    end
    if not ok then S.write(S.plan(st.cfg, prof, st), st) end   -- mixene fantes ikke: skriv alt på nytt
    return true
  end

  -- Differensial etter camber: kurven skrives direkte. Mangler mixene (første gang), skrives alt.
  function S.applyCamDiff(st, prof)
    local have = STD.ch.ailL and L.findMix(STD.ch.ailL, "KDiff")
    if have and S.writeCurve(st.cfg, prof, st, C.camDiff) then return true end
    if not have and not S.camDiffOn(st) then return S.writeCurve(st.cfg, prof, st, C.camDiff) end
    local p = S.plan(st.cfg, prof, st)
    if not p.camDiff then   -- mikstaket: får ikke plass, skriv ikke alt på nytt for hver endring
      if not S.kdWarned then L.toast("Too many mixes: no room for differential by camber", true) end
      S.kdWarned = true
      return false
    end
    S.write(p, st)
    return true
  end

  function S.applyCrowDiff(st, prof)
    local ok = true
    for _, role in ipairs({ "ailL", "ailR" }) do
      if STD.ch[role] and not L.setMix(STD.ch[role], "CDiff", { weight = S.crowDiffWeight(st, role) }) then ok = false end
    end
    if not ok then S.write(S.plan(st.cfg, prof, st), st) end   -- mixene fantes ikke: skriv alt på nytt
    return true
  end

  -- Kikkflapp: under «Maks kikkflapp» står kikkflappen på 100 % i alle FM, så full
  -- høyderor opp viser maks utslag. Ellers verdiene per FM.
  function S.snapFull(st, on)
    for fm = 0, 4 do
      if not S.SNAP_SKIP[fm] then L.setMix(VCH.snap, "Snap" .. fm, { weight = on and 100 or (st.adj.snap[fm] or 0) }) end
    end
  end

  function S.applySnapShare(st, prof, role)
    if L.setMix(STD.ch[role], "Snap", { weight = st.adj.snapShare[role] }) then return true end
    S.write(S.plan(st.cfg, prof, st), st)   -- mixen fantes ikke (andel var 0): skriv alt på nytt
    return true
  end

  function S.applyMotorEle(st)
    local h = L.round(st.adj.motorEle / 2)
    for _, c in ipairs(W.channels(st.cfg, false)) do
      if isElev(st.cfg, c.role) then L.setMix(c.ch, "MotEle", { weight = h, offset = h }) end
    end
  end

  ----------------------------------------------------------------------
  -- Skjerm for steg 5

  function S.writeScreen()
    local s = {}

    function s:enter()
      s.st = W.state()
      s.prof = W.profile()
      local was = s.st.loud
      s.st.loud = true   -- alarmer med full lyd følger med når brukeren skriver; Avbryt endrer ikke modellen
      s.p = S.plan(s.st.cfg, s.prof, s.st)
      s.st.loud = was
      s.old = W.stale() ~= nil
    end

    local function write()
      local written
      s.st.loud = true
      s.result, s.bad, written = S.write(s.p, s.st)
      if written > 0 then s.st.done.mix = true end
      W.saveState()
    end

    function s:draw(list)
      L.header("5 - Write setup")
      local y = 58
      if not s.result then
        local p = s.p
        L.text(20, y, "Writes the whole setup to the model \"" .. ((model.getInfo() or {}).name or "") .. "\":")
        y = y + 32
        local lines = {
          "Flight modes: " .. table.concat(p.fmNames, ", "),
          "Mixes: " .. p.mixCount .. " (max " .. STD.maxMixes .. ")",
          "Curves: " .. count(p.curves) .. "   Logical switches: " .. count(p.ls) ..
            "   Special functions: " .. #p.sfs .. "   Timers: " .. count(p.timers),
        }
        for _, t in ipairs(lines) do L.text(30, y, t, SMLSIZE); y = y + 24 end
        y = y + 6
        for _, e in ipairs(p.errors) do L.text(20, y, "! " .. e, SMLSIZE, L.C.warn); y = y + 24 end
        for _, e in ipairs(p.notes) do L.text(20, y, e, SMLSIZE, L.C.dim); y = y + 24 end
        L.text(20, math.max(y, 330), "Mixes on CH1-9 and CH17-24, L1-L22, special functions and", SMLSIZE, L.C.warn)
        L.text(20, math.max(y, 330) + 22, "timers 1-2 are overwritten. Values from step 4 and menu 6 are kept.", SMLSIZE, L.C.warn)
        L.btnRow(list, {
          -- Modell fra annen versjon/pilot: ENTER skal ikke skrive den ved et uhell
          { "Cancel", function() L.pop() end, { default = s.old } },
          { "Write setup", write, { primary = not s.old } },
        })
      else
        L.text(20, y, s.bad == 0 and "Done. Check the channel monitor and the flight modes." or "Done, with errors:", 0,
          s.bad == 0 and L.C.ok or L.C.warn)
        y = y + 34
        for _, r in ipairs(s.result) do
          if y > 400 then break end
          L.text(30, y, r, SMLSIZE, string.sub(r, 1, 1) == "!" and L.C.warn or L.C.text)
          y = y + 24
        end
        L.btnRow(list, { { "Done", function() L.pop() end } })
      end
    end

    return s
  end

  return S
end
