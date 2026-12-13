-- TIES – MOCK threat catalogue (mirrors SCHEM_THREATS / SCHEM_LIVE / KHAN_THREATS / KHAN_LIVE in index.html)
-- Run after schema.sql. Re-runnable: deletes and re-inserts these ids.
--
-- Notes on the mapping from the client data:
--  * Schematic threats use grid cells (20 m); stored as the cell centre in metres: x = cell_x*20+10, y = cell_y*20+10.
--  * Khan Younis threats already use metres (`pos`).
--  * Source `age` (minutes) → observed_at = now() - age. Ages are relative to the moment this script runs,
--    so reliability decays from then on (as it would for real intelligence).
--  * expires_at = freshest source + 720 min (the client's "expired" filter). T11/K11 (900 min old) are already expired.
--  * T12/K12 (no type, no position) and T16/K16 (no position) are the deliberate "empty" noise indications.
--    The schema requires type and position, so they are rejected by design and not loaded.
--  * Noise threats T9–T15 / K9–K15 have no reasons (the client never shows them) → listed in v_threats_incomplete.

set search_path = ties, public;

delete from threats where id in (
  'T1','T2','T3','T4','T5','T6','T7','T8','T9','T10','T11','T13','T14','T15','N1',
  'K1','K2','K3','K4','K5','K6','K7','K8','K9','K10','K11','K13','K14','K15','KN1');

-- id, area, type, severity, indicator, fixed_prob, x_m, y_m, in building, live, dup_of, freshest source age (min)
with t(id, area_id, type_id, severity, indicator, fixed_prob, x, y, bld, live, dup_of, min_age) as (values
  ('T1', 'schematic','ied_door',   5,'door_jump',  null::numeric, 490,250,false,false,null::text, 25),
  ('T2', 'schematic','sniper',     4,null,  .30, 130,170,false,false,null, 90),
  ('T3', 'schematic','sniper',     4,null,  .55, 210,230,false,false,null, 30),
  ('T4', 'schematic','sniper',     4,null,  .25, 270,170,false,false,null,200),
  ('T5', 'schematic','sniper',     4,null,  .60, 370,230,false,false,null, 50),
  ('T6', 'schematic','sniper',     4,null,  .20, 430,170,false,false,null,300),
  ('T7', 'schematic','sniper',     4,null,  .40, 470,230,false,false,null, 80),
  ('T8', 'schematic','ied_side',   5,'blue_barrel',null, 170,210,false,false,null, 30),
  ('T9', 'schematic','observation',3,null,  .50, 170, 50,false,false,null,100),
  ('T10','schematic','atgm',       5,null,  .40, 410,350,false,false,null,200),
  ('T11','schematic','sniper',     4,null,  .50, 330,170,false,false,null,900),
  ('T13','schematic','drone',      3,null,  .30,  70, 70,false,false,null,400),
  ('T15','schematic','ied_side',   5,null,  .30, 310,370,false,false,null, 60),
  ('N1', 'schematic','drone',      3,null,  .50, 390,270,false,true, null,  0),
  ('K1', 'khan','ied_door',   5,'door_jump',  null, 492,312,true, false,null, 25),
  ('K2', 'khan','sniper',     4,null,  .30, 382,307,false,false,null, 90),
  ('K3', 'khan','sniper',     4,null,  .55, 477,372,false,false,null, 30),
  ('K4', 'khan','sniper',     4,null,  .25, 547,392,false,false,null,200),
  ('K5', 'khan','sniper',     4,null,  .60, 637,422,false,false,null, 50),
  ('K6', 'khan','sniper',     4,null,  .20, 727,452,false,false,null,300),
  ('K7', 'khan','sniper',     4,null,  .40, 842,447,false,false,null, 80),
  ('K8', 'khan','ied_side',   5,'blue_barrel',null, 577,417,false,false,null, 30),
  ('K9', 'khan','observation',3,null,  .50, 100,600,false,false,null,100),
  ('K10','khan','atgm',       5,null,  .40, 900, 60,false,false,null,200),
  ('K11','khan','sniper',     4,null,  .50, 657,442,false,false,null,900),
  ('K13','khan','drone',      3,null,  .30, 150,550,false,false,null,400),
  ('K15','khan','ied_side',   5,null,  .30, 950,600,false,false,null, 60),
  ('KN1','khan','drone',      3,null,  .50, 627,347,false,true, null,  0)
)
insert into threats (id, area_id, type_id, severity, indicator, fixed_prob, pos_x_m, pos_y_m,
                     bound_to_building, is_live, dup_of, is_mock, observed_at, expires_at)
select id, area_id, type_id, severity, indicator, fixed_prob, x, y, bld, live, dup_of, true,
       now() - make_interval(mins => min_age), now() - make_interval(mins => min_age) + interval '720 min'
from t;

-- Duplicates (inserted after their originals so the FK holds)
insert into threats (id, area_id, type_id, severity, fixed_prob, pos_x_m, pos_y_m, dup_of, observed_at, expires_at) values
  ('T14','schematic','sniper',4,.60,370,230,'T5', now() - interval '130 min', now() - interval '130 min' + interval '720 min'),
  ('K14','khan',     'sniper',4,.60,637,422,'K5', now() - interval '130 min', now() - interval '130 min' + interval '720 min');

-- Sources (RESTRICTED – never shown to fighters)
insert into threat_sources (threat_id, source_type, quality, observed_at)
select id, k, q, now() - make_interval(mins => age) from (values
  ('T1','HUMINT',.95, 40),('T1','VISINT',.95, 25),
  ('T2','ALGO',  .80, 90),
  ('T3','VISINT',.85, 60),('T3','ALGO',  .80, 30),
  ('T4','ALGO',  .70,200),
  ('T5','HUMINT',.80,120),('T5','SIGINT',.80, 50),
  ('T6','ALGO',  .60,300),
  ('T7','SIGINT',.75, 80),
  ('T8','ALGO',  .80, 30),
  ('T9','VISINT',.80,100),
  ('T10','HUMINT',.70,200),
  ('T11','ALGO', .70,900),
  ('T13','ALGO', .60,400),
  ('T14','HUMINT',.80,130),
  ('T15','ALGO', .70, 60),
  ('N1','HUMINT',.85,  0),
  ('K1','HUMINT',.95, 40),('K1','VISINT',.95, 25),
  ('K2','ALGO',  .80, 90),
  ('K3','VISINT',.85, 60),('K3','ALGO',  .80, 30),
  ('K4','ALGO',  .70,200),
  ('K5','HUMINT',.80,120),('K5','SIGINT',.80, 50),
  ('K6','ALGO',  .60,300),
  ('K7','SIGINT',.75, 80),
  ('K8','ALGO',  .80, 30),
  ('K9','VISINT',.80,100),
  ('K10','HUMINT',.70,200),
  ('K11','ALGO', .70,900),
  ('K13','ALGO', .60,400),
  ('K14','HUMINT',.80,130),
  ('K15','ALGO', .70, 60),
  ('KN1','HUMINT',.85, 0)
) s(id, k, q, age);

-- Reasons: exactly one per kind (pattern / anomaly / terrain)
insert into threat_reasons (threat_id, kind, text_he) values
  ('T1','anomaly','צילום עדכני (לפני 25 דק׳) מראה שינוי בפתח הכניסה לעומת צילום קודם'),
  ('T1','pattern','תבנית: 3 אירועי מטען פתח בבתי קפיצה בגזרה ב-30 הימים האחרונים'),
  ('T1','terrain','צוואר בקבוק: מעבר יחיד בין החצרות לרחוב – אין כניסה חלופית למבנה'),
  ('T2','terrain','חלון בקומה 3 עם קו ראייה לכל רוחב הרחוב'),
  ('T2','pattern','2 אירועי צליפה ממבנה זה בעבר'),
  ('T2','anomaly','תריס שנפתח בשעה חריגה – לא אומת'),
  ('T3','anomaly','זוהתה תנועה חוזרת מאחורי החלון בשעה האחרונה'),
  ('T3','terrain','חלון שולט על צומת – מכסה 60 מ׳ מהציר'),
  ('T3','pattern','עמדת ירי שתועדה במבצע קודם'),
  ('T4','terrain','חלון גבוה מעל קשת המעבר'),
  ('T4','pattern','דפוס כללי: מבנים בני 4 קומות לאורך הרחוב'),
  ('T4','anomaly','אין אינדיקציה טרייה – מידע בן 3 שעות'),
  ('T5','anomaly','דיווח על חוליה שנכנסה למבנה הבוקר'),
  ('T5','pattern','מבנה שולט ששימש לירי נק״ל בעבר'),
  ('T5','terrain','זווית ירי ישירה לאורך 80 מ׳ של הציר'),
  ('T6','terrain','חלון פינתי עם קו ראייה חלקי'),
  ('T6','pattern','התאמה חלשה לדפוס היסטורי'),
  ('T6','anomaly','מידע ישן (5 שעות) ממקור יחיד'),
  ('T7','anomaly','פעילות חריגה בסביבת המבנה'),
  ('T7','terrain','שולט על הכניסה למתחם היעד'),
  ('T7','pattern','סמיכות למטרה מוכרת'),
  ('T8','anomaly','זיהוי אוטומטי: חבית כחולה בשולי הציר שלא הופיעה אתמול'),
  ('T8','pattern','אינדיקטור ״חבית כחולה״ סומן ״נקי״ במקרים קודמים – משקלו הופחת'),
  ('T8','terrain','רוחב הרחוב מאפשר מעקף של 4 מ׳'),
  ('N1','anomaly','דיווח חי מכוח שכן: רחפן מרחף מעל החצרות'),
  ('N1','pattern','שימוש ברחפני תקיפה בגזרה בשבוע האחרון'),
  ('N1','terrain','חצרות פתוחות למעלה – אין כיסוי עילי'),
  ('K1','anomaly','צילום עדכני (לפני 25 דק׳) מראה שינוי בפתח המבנה לעומת צילום קודם'),
  ('K1','pattern','תבנית: אירועי מטען פתח במבני מעבר בגזרה בחודש האחרון'),
  ('K1','terrain','צוואר בקבוק: המבנה הוא המעבר היחיד מהסמטאות לציר – אין כניסה חלופית'),
  ('K2','terrain','חלון בקומה 3 עם קו ראייה לאורך הציר המערבי'),
  ('K2','pattern','2 אירועי צליפה ממבנה זה בעבר'),
  ('K2','anomaly','תריס שנפתח בשעה חריגה – לא אומת'),
  ('K3','anomaly','זוהתה תנועה חוזרת מאחורי החלון בשעה האחרונה'),
  ('K3','terrain','שולט על הצומת המרכזי – מכסה 60 מ׳ מהציר'),
  ('K3','pattern','עמדת ירי שתועדה במבצע קודם'),
  ('K4','terrain','גג גבוה מעל הציר'),
  ('K4','pattern','דפוס כללי: מבנים רב-קומתיים לאורך הציר'),
  ('K4','anomaly','אין אינדיקציה טרייה – מידע בן 3 שעות'),
  ('K5','anomaly','דיווח על חוליה שנכנסה למבנה הבוקר'),
  ('K5','pattern','מבנה שולט ששימש לירי נק״ל בעבר'),
  ('K5','terrain','זווית ירי ישירה לאורך 80 מ׳ של הציר'),
  ('K6','terrain','חלון פינתי עם קו ראייה חלקי'),
  ('K6','pattern','התאמה חלשה לדפוס היסטורי'),
  ('K6','anomaly','מידע ישן (5 שעות) ממקור יחיד'),
  ('K7','anomaly','פעילות חריגה בסביבת המבנה'),
  ('K7','terrain','שולט על הכניסה למתחם היעד'),
  ('K7','pattern','סמיכות למטרה מוכרת'),
  ('K8','anomaly','זיהוי אוטומטי: חבית כחולה בשולי הציר שלא הופיעה אתמול'),
  ('K8','pattern','אינדיקטור ״חבית כחולה״ סומן ״נקי״ במקרים קודמים – משקלו הופחת'),
  ('K8','terrain','רוחב הציר מאפשר מעקף של 4 מ׳'),
  ('KN1','anomaly','דיווח חי מכוח שכן: רחפן מרחף מעל הסמטאות'),
  ('KN1','pattern','שימוש ברחפני תקיפה בגזרה בשבוע האחרון'),
  ('KN1','terrain','סמטאות וחצרות פתוחות למעלה – אין כיסוי עילי');
