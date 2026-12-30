/* WAiNK IT 2.0 : confie scripts/ à VISE et, à la demande du script, presse Rond (B) sur la manette le temps de quitter WAiNK
 * par sa propre invite BACK. Demande : PAD::IS_CONTROL_RELEASED(0, 0x57414B42), lecture sans effet pour le jeu.
 * Autre demande, 0x57414B52 : le jeu croit R1 relâché jusqu'à ce qu'il le soit vraiment (sinon il finit son scan sans sa cible et montre une fiche).
 * cc -shared -fPIC -O2 -Wall -Wextra -fvisibility=hidden waink_module.c -o libwaink_it_2.so */
#define _GNU_SOURCE
#include "pengvin_mod.h"
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#define LOG(h, niveau, texte) (h)->log((h)->ctx, (niveau), PENGVIN_UTF8_LIT(texte))
#define RVA 0x4BCF660u          /* PAD::IS_CONTROL_RELEASED */
#define DEMANDE 0x57414B42u
#define SANS_R1 0x57414B52u
static const uint8_t CODE[6] = {0x56, 0x57, 0x48, 0x83, 0xEC, 0x28};
static const pengvin_host_api_t *hote;
static int64_t fin;             /* Rond est tenu jusque-là, en ms */
static uint32_t demandes, dites;
static uint32_t cacher;          /* 1 : demandé ; 2 + n : en cours sur la manette n */
static int64_t limite;          /* une demande qui ne trouve pas R1 tenu tombe vite */
static int64_t ms(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000ll + t.tv_nsec / 1000000; }
static void entendre(uintptr_t u, pengvin_regs_t *r) {
    (void)u;
    if (r->rcx <= 0x10000) return;
    const uint64_t *c = (const uint64_t *)r->rcx;
    if (((uint32_t)c[2] & 0xFF) < 2 || c[0] <= 0x10000) return;
    const uint32_t quoi = (uint32_t)((const uint64_t *)c[0])[1];
    if (quoi == SANS_R1) { __atomic_store_n(&limite, ms() + 100, __ATOMIC_RELEASE); __atomic_store_n(&cacher, 1, __ATOMIC_RELEASE); }
    if (quoi != DEMANDE) return;
    __atomic_store_n(&fin, ms() + 130, __ATOMIC_RELEASE);
    __atomic_fetch_add(&demandes, 1, __ATOMIC_RELAXED);
}
static uint32_t manette(uintptr_t u, uint32_t slot, bool branchee, pengvin_pad_t *pad) {
    (void)u;
    if (branchee && pad && ms() < __atomic_load_n(&fin, __ATOMIC_ACQUIRE)) pad->buttons |= PENGVIN_PAD_B;
    const uint32_t c = __atomic_load_n(&cacher, __ATOMIC_ACQUIRE);
    if (c == 0 || !pad) return 0;
    if (c == 1 && ms() > __atomic_load_n(&limite, __ATOMIC_ACQUIRE)) { __atomic_store_n(&cacher, 0, __ATOMIC_RELEASE); return 0; }
    const bool tenu = branchee && (pad->buttons & PENGVIN_PAD_RIGHT_SHOULDER);
    if (tenu && (c == 1 || c == slot + 2)) {
        __atomic_store_n(&cacher, slot + 2, __ATOMIC_RELEASE);
        pad->buttons &= ~PENGVIN_PAD_RIGHT_SHOULDER;
    } else if (c == slot + 2) __atomic_store_n(&cacher, 0, __ATOMIC_RELEASE); /* lâché pour de bon */
    return 0;
}
static void tick(uintptr_t u, uint32_t f, double dt, bool pret) {
    (void)u; (void)f; (void)dt; (void)pret;
    const uint32_t n = __atomic_load_n(&demandes, __ATOMIC_RELAXED);
    if (n != dites && dites < 40) LOG(hote, PENGVIN_LOG_INFO, "Rond pressé pour quitter WAiNK");
    dites = n;
}
__attribute__((visibility("default")))
bool pengvin_mod_entry(const pengvin_host_api_t *h, pengvin_mod_callbacks_t *cb) {
    if (!h || !cb || h->abi_version != PENGVIN_MOD_ABI_VERSION || h->size < offsetof(pengvin_host_api_t, actions_ext)) return false;
    hote = h;
    for (size_t i = 0; i < h->mod_dir.len; i++) {
        const uint8_t c = h->mod_dir.data[i];
        if (c < 0x20 || c == '"' || c == '\\') { LOG(h, PENGVIN_LOG_ERROR, "chemin du mod non pris en charge"); return false; }
    }
    char json[4096];
    const int n = h->mod_dir.len == 0 || h->mod_dir.len > 4000 ? -1
        : snprintf(json, sizeof json, "{\"dir\":\"%.*s/scripts\"}", (int)h->mod_dir.len, (const char *)h->mod_dir.data);
    if (n <= 0 || (size_t)n >= sizeof json) { LOG(h, PENGVIN_LOG_ERROR, "chemin du mod vide ou trop long"); return false; }
    /* Sans le crochet, le reste du mod marche quand même : le script s'en aperçoit et ferme WAiNK autrement. */
    uint8_t l[6] = {0};
    const uintptr_t a = h->title_base + RVA;
    const int m = open("/proc/self/mem", O_RDONLY | O_CLOEXEC);
    const bool bon = m >= 0 && pread(m, l, 6, (off_t)a) == 6 && !memcmp(l, CODE, 6);
    if (m >= 0) close(m);
    if (bon && h->hooks.stage_entry && h->hooks.stage_entry(h->hooks.ctx, a, CODE, 6, entendre, NULL, 0, NULL)) {
        cb->on_gamepad = manette;
        cb->tick = tick;
        LOG(h, PENGVIN_LOG_INFO, "prêt à presser Rond et à lâcher R1");
    } else LOG(h, PENGVIN_LOG_WARN, "Rond indisponible : autre version du jeu ?");
    if (!h->events.emit(h->events.ctx, PENGVIN_UTF8_LIT("vise:register_scripts"), (pengvin_utf8_t){(const uint8_t *)json, (size_t)n}, 0)) {
        LOG(h, PENGVIN_LOG_ERROR, "VISE n'a pas pu être prévenu : scripts non chargés");
        return false;
    }
    LOG(h, PENGVIN_LOG_INFO, "scripts confiés à VISE");
    return true;
}
