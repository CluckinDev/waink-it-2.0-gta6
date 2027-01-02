--!strict
-- Une ligne de plus dans la liste d'actions du jeu, en bas à droite (système UI_PROMPT du jeu, aucun dessin).
-- Ne pas la rattacher au personnage (_UI_PROMPT_CONTEXT_SET_ENTITY) : elle est acceptée mais ne s'affiche pas (vu le 27/12).
-- La créer quand il est visé, la retirer ensuite. Le jeu ne garde qu'une action par bouton : choisir un bouton libre.
local Liste = {}

-- Les boutons « options de la cible » du jeu, valables pendant que L2 est tenu.
Liste.ROND = 0xD10A3A36 -- INPUT_INTERACT_LOCKON_A : nos ventes
Liste.CARRE = 0x26A18F47 -- INPUT_INTERACT_LOCKON_NEG : souvent pris par « TAUNT »
Liste.TRIANGLE = 0x09A92B8B -- INPUT_INTERACT_LOCKON_Y : pris par « SELL » chez les prêteurs
local VISER = 0xF8982F00

local FONDU = 0.6 -- s : cachée d'abord, pour laisser au jeu son fondu, supprimée ensuite

local textes: { [string]: number } = {}
type Ligne = { id: number, nom: string, reste: number }
local lignes: { [number]: Ligne } = {} -- à l'écran
local sortantes: { Ligne } = {} -- cachées, bientôt supprimées
local a_montrer: { number } = {}
local tenu = false
-- Préparées. Dès l'appui sur L2, avant même que le jeu ait choisi la personne, les
-- dernières lignes montrées sont recréées, cachées ; celle qu'il faut n'a plus qu'à s'allumer, à l'image même où la personne est visée. Ce qui
-- n'a pas servi est supprimé aussitôt la personne connue : une ligne cachée garderait son bouton.
local habituelles: { { texte: string, bouton: number } } = {}
local preparees: { Ligne } = {}
local prepare_t = 0.0
local PREPAREES_MAX = 2
local visee: string? = nil
Liste.bascule = false -- L2 vient d'être appuyé ou lâché, ou la personne visée vient de changer : regarder tout de suite

local function appel(nom: string, sig: string, ...: any): (boolean, any)
    local ok, v = pcall(vise.native.call, nom, sig, ...)
    return ok, v
end
local function cle(texte: string): number?
    if textes[texte] ~= nil then
        return textes[texte]
    end
    local pont = (vise :: any).gameui
    if type(pont) ~= "table" or type(pont.text_key) ~= "function" then
        return nil
    end
    local ok, n = pcall(pont.text_key, texte)
    if ok and type(n) == "number" and n > 0 then
        textes[texte] = n
        return n
    end
    return nil
end

function Liste.vise(): boolean -- L2 tenu
    local ok, v = appel("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, VISER)
    return ok and v == true
end
function Liste.existe(id: number): boolean
    local ok, v = appel("HUD::_UI_PROMPT_IS_VALID", "i32->b", id)
    return ok and v == true
end
local function montrer(id: number, oui: boolean)
    appel("HUD::_UI_PROMPT_SET_VISIBLE", "i32,b->", id, oui)
end
local function supprimer(id: number)
    appel("HUD::_UI_PROMPT_DELETE", "i32->", id)
end
local tampon = buffer.create(16)
local RIEN = string.rep("\0", 16)
local function cible(): string?
    local ok, oui = appel("PLAYER::GET_PLAYER_INTERACTION_TARGET_ENTITY", "i32,buf,b,b->b", 0, tampon, false, false)
    local h = if ok and oui == true then buffer.tostring(tampon) else RIEN
    return if h ~= RIEN then h else nil
end
local fabriquer: (texte: string, bouton: number) -> (number?, string?)
local function oublier_preparees()
    for _, l in preparees do
        supprimer(l.id)
    end
    table.clear(preparees)
end
-- À appeler au début de chaque image.
function Liste.tick(dt: number)
    local v = Liste.vise()
    -- La personne visée, lue à chaque image tant que L2 est tenu : le jeu la choisit souvent quelques images après l'appui,
    -- et nos lignes arrivaient alors après les siennes (28/12).
    local c = if v then cible() else nil
    Liste.bascule = v ~= tenu or c ~= visee
    if v and not tenu and c == nil then
        prepare_t = 0
        for _, h in habituelles do
            local id = fabriquer(h.texte, h.bouton)
            if id ~= nil then
                table.insert(preparees, { id = id, nom = h.texte .. h.bouton, reste = 0 })
            end
        end
    elseif #preparees > 0 then
        -- une image entière après le choix de la personne pour s'en servir, 1 s au plus à attendre
        prepare_t += dt
        if not v or prepare_t > 1 or (visee ~= nil and not Liste.bascule) then
            oublier_preparees()
        end
    end
    tenu, visee = v, c
    for _, id in a_montrer do
        if lignes[id] ~= nil then
            montrer(id, true)
        end
    end
    table.clear(a_montrer)
    for i = #sortantes, 1, -1 do
        local l = sortantes[i]
        l.reste -= dt
        if l.reste <= 0 then
            supprimer(l.id)
            table.remove(sortantes, i)
        end
    end
end
function Liste.creer(texte: string, bouton: number): (number?, string?)
    local nom = texte .. bouton
    for i, h in habituelles do
        if h.texte == texte and h.bouton == bouton then
            table.remove(habituelles, i)
            break
        end
    end
    if bouton == Liste.ROND or bouton == Liste.CARRE or bouton == Liste.TRIANGLE then -- celles qu'on voit pendant L2 seulement
        table.insert(habituelles, 1, { texte = texte, bouton = bouton })
    end
    habituelles[PREPAREES_MAX + 1] = nil
    for i, l in preparees do
        if l.nom == nom and Liste.existe(l.id) then
            table.remove(preparees, i)
            lignes[l.id] = l
            montrer(l.id, true)
            return l.id, nil
        end
    end
    for i = #sortantes, 1, -1 do -- la même en train de sortir : on la ramène ; une autre bloquerait le bouton
        local l = table.remove(sortantes, i) :: Ligne
        if l.nom == nom and Liste.existe(l.id) then
            lignes[l.id] = l
            montrer(l.id, true)
            return l.id, nil
        end
        supprimer(l.id)
    end
    for i = #preparees, 1, -1 do -- une autre, préparée sur le même bouton, le garderait
        if string.sub(preparees[i].nom, -#tostring(bouton)) == tostring(bouton) then
            supprimer(table.remove(preparees, i).id)
        end
    end
    local id, err = fabriquer(texte, bouton)
    if id == nil then
        return nil, err
    end
    lignes[id] = { id = id, nom = nom, reste = 0 }
    table.insert(a_montrer, id) -- montrée à l'image suivante : le jeu fait son fondu d'entrée
    return id, nil
end
function fabriquer(texte: string, bouton: number): (number?, string?) -- cachée
    local t = cle(texte)
    if t == nil then
        return nil, "texte refusé"
    end
    local ok, id = appel("HUD::_UI_PROMPT_REGISTER_BEGIN", "->i32")
    if not ok or type(id) ~= "number" or id == 0 then
        return nil, "invite refusée : " .. tostring(id)
    end
    for _, e in {
        { "HUD::_UI_PROMPT_SET_TYPE", "i32,i32->", 7 },
        { "HUD::_UI_PROMPT_SET_TYPE", "i32,i32->", 17 },
        { "HUD::_UI_PROMPT_SET_CONTROL_ACTION", "i32,u32->", bouton },
        { "HUD::UI_PROMPT_SET_TEXT", "i32,u32->", t },
        { "HUD::_UI_PROMPT_SET_STANDARD_MODE", "i32,i32->", 0 },
    } :: { { any } } do
        local bien, err = appel(e[1], e[2], id, e[3])
        if not bien then
            supprimer(id)
            return nil, e[1] .. " : " .. tostring(err)
        end
    end
    local fin, err = appel("HUD::_UI_PROMPT_END_REGISTRATION", "i32->", id)
    if not fin then
        supprimer(id)
        return nil, tostring(err)
    end
    montrer(id, false)
    return id, nil
end
function Liste.pressee(id: number): boolean
    for _, nom in { "HUD::_UI_PROMPT_IS_JUST_PRESSED", "HUD::_UI_PROMPT_IS_PRESSED" } do
        local ok, v = appel(nom, "i32->b", id)
        if ok and v == true then
            return true
        end
    end
    return false
end
function Liste.retirer(id: number)
    local l = lignes[id]
    if l == nil then
        return
    end
    lignes[id] = nil
    l.reste = FONDU
    montrer(id, false)
    table.insert(sortantes, l)
end
-- Au déchargement du script.
function Liste.rendre()
    oublier_preparees()
    for _, l in sortantes do
        supprimer(l.id)
    end
    table.clear(sortantes)
    for id in lignes do
        supprimer(id)
    end
    table.clear(lignes)
    local pont = (vise :: any).gameui
    for _, n in textes do
        if type(pont) == "table" and type(pont.text_key_release) == "function" then
            pcall(pont.text_key_release, n)
        end
    end
    table.clear(textes)
end

return Liste
