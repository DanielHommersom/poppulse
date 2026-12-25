# Advertenties (zonder tracking)

Alles zit achter `Platform` (`autoload/platform.gd`): `can_show_rewarded`, `show_rewarded`, `maybe_show_interstitial`, `start_ads`. Backend op een toestel: `platform/admob_ads.gd`; desktop / zonder native plugin: `platform/mock_ads.gd`.

## Plugin (geïnstalleerd)

[Poing Studios godot-admob](https://github.com/poingstudios/godot-admob-plugin) **v5.1.0** (getest t/m Godot 4.7.2, Google Mobile Ads iOS 13.9.0, UMP 3.1.0):

- `addons/admob/` — de GDScript-API + editor-plugin (aanzetten: Project ▸ Project Settings ▸ Plugins ▸ AdMob).
- `addons/admob/ios/bin/` — de iOS-library (`ios-template-v4.7.2.zip`, alleen `ads`, geen mediation). De Google-SDK's komen via Swift Package Manager mee bij het exporteren.
- Project Settings ▸ `admob/general/ios/app_id` = `ca-app-pub-3366446717708247~4912469721`. De plugin schrijft zelf `GADApplicationIdentifier` en de SKAdNetwork-lijst in de Info.plist; die horen dus **niet** in *Additional Plist Content*.
- Updaten: nieuwe release downloaden, `addons/admob` vervangen, de iOS-template van dezelfde versie in `addons/admob/ios/bin/` zetten.

## Ad units

`data/ads.json` → `units.<os>.<rewarded|interstitial>.test|release`. Debug-builds gebruiken altijd Googles test-units; release-builds de echte (iOS: rewarded `…/3435736524`, interstitial `…/9123177472`).

Elke rewarded-knop heeft een eigen unit (`rewarded.placements`), allemaal van het type **Rewarded** in AdMob: `continue` `…/9050703824`, `daily_retry` `…/2012175262`, `level_trial` `…/4063944337`, `style_trial` `…/2207937186`. De oude units "Rewarded - …" (`…/6999653961`, `…/2619369913`, `…/1747327283`, `…/3713968896`) waren per ongeluk als Interstitial aangemaakt; versies t/m 1.1 (build 6) gebruiken ze nog, dus pas verwijderen als die versies uit gebruik zijn.

## Geen tracking, geschikt voor kinderen (vanaf 1.1.1 build 8)

Pop Pulse is 4+ en wordt ook door kinderen gespeeld. Daarom geldt voor **alle** spelers:

- `AdMobAds.child_safe_configuration()` markeert elke aanvraag als kindgericht (`tag_for_child_directed_treatment` en `tag_for_under_age_of_consent`), met maximaal contentrating **G**. Google personaliseert dan niet en krijgt geen IDFA. Dit wordt gezet vóór `MobileAds.initialize`.
- `npa=1` op elke aanvraag; Googles publisher first-party ID staat uit.
- Geen ATT-vraag, geen eigen uitlegscherm, geen UMP-formulier en geen knop CHANGE AD CONSENT. `GodotxATT` staat uit in de presets en `NSUserTrackingUsageDescription` is weg.
- Eerder gegeven antwoorden (t/m 1.1) worden bij de eerste start gewist (`Platform._forget_old_consent`).

De SDK start na de splash (`Platform.start_ads`). Premium → de SDK wordt nooit gestart.

Zonder toestemmingsformulier komen in de EER/VK alleen **limited ads** in aanmerking. Laat in AdMob ▸ Privacy & messaging ▸ European regulations *Programmatic limited ads* aan staan (standaard aan). De bestaande berichten daar pas verwijderen als versies t/m 1.1 uit gebruik zijn; **IDFA explainer** niet publiceren.

Controle op een toestel: het Xcode-log toont `AdMob requestConfiguration: maxAdContentRating=G, tagForChildDirectedTreatment=1, …`.

## Frequentie (build 2, `data/ads.json`)

**Interstitials** (alleen bij resultaten ▸ menu / volgend potje, `core/ad_rules.gd`):
- eerste sessie pas vanaf het **3e afgeronde potje** (`first_session_after_runs`), daarna vrij volgens de regels hieronder;
- nieuwe sessie = koude start **of terugkomen na ≥ 30 min** op de achtergrond (`session_gap_seconds`);
- minimaal **3 potjes** en **90 s** tussen twee interstitials;
- niet na het **allereerste potje van een modus** (`skip_first_run_per_mode`); records blokkeren niet meer;
- niet direct na een rewarded video; nooit met Premium, nooit tijdens spelen/pauze/opstarten.

**Rewarded** (altijd vrijwillig, knop alleen als er een video klaarstaat):
| Placement | Waar | Beloning |
|---|---|---|
| `continue` | resultaat (normaal potje) | doorspelen |
| `daily_retry` | resultaat (Daily) | extra officiële poging |
| `style_trial` | Style ▸ premium thema / bubble / geluid | 24 uur gebruiken (`unlocks.trials`, sleutel `id` of `kind:id`) |
| `level_trial` | Premium-scherm bij een vergrendeld level (51–300, alleen als het via voortgang bereikbaar is) | dat level 1× spelen; RETRY/NEXT daarna gaan weer via het slot |

Verlopen trials vallen bij de volgende start terug op de standaard (thema Neon, bubble Round, geluid Classic).

## Premium-tip na interstitials (1.0.1)

Na de **5e interstitial** (teller `ads.interstitials_shown`) toont het eerstvolgende resultaatscherm één keer het Premium-scherm met "Tired of ads? Remove them forever" (`ads.ads_tip_done`). Telt als de upsell van die sessie.

## Review-vraag (1.0.1)

Apple's beoordelingsvenster (`PopPulseNative.request_review` → `SKStoreReviewController`) bij een blij moment: nieuw record (niet het 1e potje van een modus), 3 sterren op een level of een Daily-streakmijlpaal. Regels in `core/review_rules.gd`: vanaf de 3e sessie en 10 potjes, niet in dezelfde pauze als een Premium-aanbod of rewarded video, en hooguit eens per 120 dagen (`review.last_asked`). Apple toont hem zelf maximaal 3× per jaar, nooit in TestFlight; in een development-build altijd.

