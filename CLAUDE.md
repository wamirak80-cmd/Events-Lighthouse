# فنار الأحداث — Events Lighthouse

Portable Windows desktop app (Flutter + SQLite) for the International Cooperation Directorate (مديرية التعاون الدولي) of the Iraqi Ministry of Interior. It monitors international news from RSS feeds, writes AI assessments of each foreign country's bearing on Iraq, keeps a threat register, analysts' views, scenarios and an events calendar, and produces two one-page A4 daily reports (news and analytical) in Arabic and English, as PDF and Word. A presentation mode (F5) runs 24/7 on the screen in front of the Minister. Bilingual UI: Arabic RTL and English LTR.

The user writes in Arabic (Iraqi dialect) and is not a programmer: answer in Arabic, simply, without jargon.

## Content scope (user's decision, 2026-12-06)
News, analyses and reports cover only international politics, security situations, threats, wars and conflicts, terrorism and international agreements, their reflection on the world and the region, and their direct impact on Iraq's stability and security. Never personal, local or human-interest news of other countries (family crimes, accidents, celebrities, sports, lifestyle, culture, entertainment).

## Rules from the specification (keep them verbatim)
- «النطاق دولي فقط: لا تجلب الأخبار المحلية العراقية.»
- «ممنوع استخدام أي وسيلة إعلام إسرائيلية كمصدر.»
- «إسرائيل لا تظهر في أي قائمة دول ولا على الخريطة كدولة. تهديداتها وأفعالها تُذكر فقط داخل ملف التهديدات والتحليل الإقليمي، نقلاً عن المصادر العالمية والعربية.»
- «كل خبر وكل تحليل وكل سيناريو يحمل اسم مصدره ورابطه وتاريخه. لا يُعرض شيء بدون مصدر.»
- «النموذج لا يخترع خبراً ولا كاتباً ولا مؤسسة ولا اقتباساً. إذا لم يجد مادة حقيقية يكتب «لا توجد تطورات» أو ينبّه إلى النقص.»
- «المحتوى يُعاد صياغته بإيجاز، بدون نسخ فقرات من المصادر.»
- «التوصيات تقتصر على اختصاص وزارة الداخلية، ولا تدخل في عمل وزارتي الخارجية والهجرة.»
- «أي نص يعدّله الموظف يدوياً لا يُكتب فوقه عند التحديث التلقائي. أي عملية تمسح أو تستبدل بيانات تحتاج تأكيداً صريحاً.»
- «لا يُحذف أي شيء تلقائياً، والأرشيف يبقى كاملاً.»
- «المفتاح يُحفظ في ملف إعدادات محلي ولا يُكتب داخل الكود.»
- «تحقق فعلياً من أن كل خلاصة تعمل قبل اعتمادها… ولا تخترع رابطاً.»
- «إذا لم تجد صورة، اترك مكانها فارغاً وأخبرني. لا ترسم بديلاً ولا تولّد صورة.» (The app icon is the lighthouse image the user supplied.)
- Wording: «معالي وزير الداخلية»، «تسنّم المنصب»; the issuing body is «مديرية التعاون الدولي».
- Report header: the two logos in assets/logos only; no flag, no names, no signatures.
- File and folder names in English or Arabic, never Arabic transliterated into Latin letters ("Events_Lighthouse", not "Fanar").
- An edit in one language flags the other language for review.
- The user's source folders D:\MOI_International_Cooperation and cooperacion: «انسخ فقط: لا تنقل ولا تعدّل ولا تحذف أي شيء من تلك المجلدات».

## Layout
- `lib/core` — settings (storage/config/settings.json and secrets.json), i18n (every UI string in Arabic and English), dates (Baghdad UTC+3, Hijri), system helpers (autostart through a .vbs in the Windows Startup folder, desktop shortcut).
- `lib/data` — SQLite schema and migrations (`database.dart`, `PRAGMA user_version`) and repositories.
- `lib/services` — `news_service.dart` (RSS fetch every 10 minutes; rule tagging in `classify.dart`), `ai/` (`ai_client.dart`: Gemini and Claude; `analysis_service.dart`: daily country assessments; `insights_service.dart`: threats, analysts, scenarios, calendar; `translation_service.dart`), `reports/` (`report_model.dart` → `pdf_writer.dart` / `docx_writer.dart`), `backup_service.dart`.
- `lib/ui` — pages, ticker, presentation mode.
- `map/world.geojson` — borders from Natural Earth 10m (international borders; Golan→SY, Shebaa→LB, East Jerusalem→PS; Israel unnamed and uncoloured).
- `tools/` — `build_release.ps1` (packages the portable folder), `db_stats.dart`, `capture_window.ps1`, `package/` (user guide دليل_الاستخدام.txt and the shortcut script).
- Not in git: `build/`, `dist/` (the portable app with its storage: database, settings, API keys, reports, backups, logs). Copy `dist\Events_Lighthouse` by hand to move the running app to another PC.

## Mobile version (2026-12-07)
- A read-only web page for iPhone and Android: `assets/mobile/index.html` (plain HTML/JS, Arabic RTL and English, navy and gold) and `manifest.webmanifest` (add to home screen).
- `lib/services/mobile_publish_service.dart` builds a JSON snapshot of what the app shows (48 h of news, the daily digest, country assessments, threats, analysts, scenarios, calendar, the latest report PDFs) and publishes it with the page to the branch `mobile` through the GitHub web API: one commit with no parent, force-updated, so the repository keeps no history of it. GitHub Pages serves the branch at https://wamirak80-cmd.github.io/Events-Lighthouse/ (turned on by the app the first time, if the token has Pages permission).
- Needs a fine-grained GitHub token for this repository only (Contents and Pages: read and write), entered by the user in Settings → API Keys (`githubToken` in secrets.json). Settings → Mobile version: on/off, interval (default 30 min), "Update now", the link and the last result.
- GitHub Pages on the free plan needs the repository to be public (the user made it public on 2026-12-06 and agreed to a public page). The PC must stay on for the page to update; the page warns when the data is over two hours old.
- Tests: `test/mobile_snapshot_test.dart` builds a database with sample rows and checks the snapshot; `test/mobile_publish_test.dart` publishes to a fake local GitHub server and checks the calls and the two-PC rule; `test/classify_test.dart` checks the topic rules. Run `flutter test -j 1` (both use the same storage folder). On Linux the build hook of window_manager needs the GTK and Xi development packages.
- Map tab (2026-12-07): `assets/mobile/world.json` (~160 KB) is made from `map/world.geojson` by `dart run tools/make_mobile_map.dart` (re-run it when the desktop map file changes) and published as `world.json`. Same rules as the desktop map: Iraq gold, monitored countries coloured by `tension` in the snapshot (`AnalysisRepo.tensionByIso()`, the desktop rule), other territories (Israel included) neutral land, unnamed, not tappable.
- The public page's header shows, above «فنار الأحداث», the Ministry of Interior logo on the right (`assets/mobile/moi.png`), the directorate logo on the far left (`assets/mobile/directorate.png`) and the names «مديرية التعاون الدولي / وزارة الداخلية» centred (user's decision, 2026-12-12; it replaces the 2026-12-07 rule of showing only the app name). The manifest keeps the app name only.
- Iraq status (user's decision, 2026-12-25): Iraq's internal politics is not followed, so Iraq shows the *effect of events on it*, 1 طبيعي to 5 حرج. It must follow the news (the user rejected a rule based on standing threats, which stayed critical): iraq_status_service.dart asks the model about the Iraq headlines of the last 24 h, after translation, at most every 3 h (12 h with nothing new); stored in the iraqStatus setting; unknown when older than 24 h. Desktop map and phone page, labelled an automatic estimate, not an official position. Iraq is clickable on both maps and opens its own page (status, threats and news naming Iraq).
- All states followed (user's decision, 2026-12-29): 194 countries (lib/data/world_seed.dart, database v8), grouped by continent for the new ones; Israel is still never listed and Iraq has its own status. New ones are "brief": they cost an AI request only when they have news.
- Short link (2026-12-12): https://fanar-iq.pages.dev is a Cloudflare Pages project (`fanar-iq`, source in `cloud/short_link/`) that relays the GitHub Pages site, so it follows every publish by itself.
- GitHub setup done 2026-12-07: fine-grained token "Events Lighthouse mobile" (no expiry, chosen by the user; Contents + Pages read/write) pasted by the user into the app. That token gets 403 on POST /pages, so Pages was turned on once with `gh` (branch `mobile`, root). In the built-in browser of the Claude app the token page's Copy button fails: copy the field with Ctrl+A, Ctrl+C. The first "Update now" stayed on "updating" with no GitHub traffic; restarting the app fixed it.
- Two PCs, one page (user's decision, 2026-12-07): the work PC and the home PC both publish to the same link, one at a time. The branch carries `publisher.json` (a random id per PC from `mobilePublisherId`, never the PC name; publish time; last keyboard/mouse use from `lib/core/user_activity.dart`). A PC publishes if it published last, if the other has not published for max(45 min, 2 × interval + 5), or if someone used it in the last 10 min and nobody used the other at its last publish; otherwise it waits ("standby", shown in Settings). "Update now" always takes over. The home PC has its own token "Events Lighthouse mobile - home PC" (expires 2027-01-06).
- The page is public, so when an AI key is set its news feed shows only items the model has checked as within the field (`scope` 1 or 4). Unchecked items (e.g. while the free quota is used up) wait for that check.
- PCs off (user's decision, 2026-12-07): `.github/workflows/mobile-news.yml` runs `flutter test cloud/news_update_test.dart` at :07 and :37 every hour (free on a public repository). If no PC has published for 75 min it fetches the news into a fresh database with the app's sources and rules and merges the last 48 h into the branch's data.json (`MobilePublishService.mergeCloudNews`; ids from 1e12 + hash of the link; other sections untouched; `analysisAt` = the PC's last publish, shown as a note on the page). No AI key in the cloud: no translation, no model check, so only headlines passing `Classifier.isClearlyInField` (a security or political word) are added. It writes publisher.json id `cloud`; any PC takes over from it at once. Local trial without publishing: set `CLOUD_OUT` to a file path and run the same command. GitHub disables scheduled workflows of a public repository after 60 days without activity; the PCs' publishes keep it active.
- Phone page refresh button (⟳): spins while loading, then a short message (refreshed / no connection). Before 2026-12-07 it gave no feedback and looked inactive.

## Second PC (home, 2026-12-07)
- Installed app at D:\Events_Lighthouse (not a git folder). Source at D:\Dev\Events-Lighthouse, Flutter at D:\Dev\flutter, Git and VS Build Tools 2022 installed. Deploy: build, close the app, back up the database, `robocopy dist\Events_Lighthouse D:\Events_Lighthouse /E /XD storage`, start the exe.

## Build and run (Windows only)
- Needs Flutter 3.50.x, Visual Studio Build Tools 2022 with the C++ workload, and Git. On the original PC Flutter is at D:\Dev\flutter (put `D:\Dev\flutter\bin` on PATH first).
- Keep the project in a path without spaces or Arabic characters (CMake/MSBuild).
- `flutter pub get`, `flutter analyze`, then `powershell -ExecutionPolicy Bypass -File tools\build_release.ps1` → `dist\Events_Lighthouse` (renames the exe; never touches `dist\...\storage`).
- The exe and `data\app.so` are locked while the app runs: close the app first (graceful close with CloseMainWindow, Stop-Process only if needed). Back up `storage\events_lighthouse.db` into `storage\backups` before deploying or changing data.
- Flutter 3.50 uses `package:material_ui` (not flutter/material) and window_manager 0.7 through `legacy.dart`. Keep BINARY_NAME as it is (renaming breaks the generated CMake; the packaging script renames the exe).
- Inspect the live database without the app: put a script at `tools\_name.dart` (ignored by git), `dart run` it from the project root (a script outside the project cannot load sqlite3.dll), delete it afterwards.
- Check PDFs by rendering them to PNG with WinRT Windows.Data.Pdf (no poppler on the PC). The Cairo font lacks U+FEF1, so pdf_writer writes U+FEEF and strips harakat; the pdf package already mirrors brackets in RTL.
- Startup quirk: main.dart restores and re-maximizes the window once after 2 s, because the first frame can keep the old size.

## AI (Gemini free tier by default)
- The key lives in `storage\config\secrets.json` (geminiApiKey) and is entered by the user in the app (Settings → API Keys). Never write a key into code or files yourself.
- Free-tier limits are per Google Cloud project and per model. On this project gemini-3.8-flash allows 20 requests a day (December 2026). Free text models: gemini-4-hydrogen, gemini-3.8-flash, gemini-3.6-flash, gemini-3.5-flash-lite, gemini-3.1-flash-lite. Quotas reset at midnight Pacific time (about 11:00 Baghdad). The free tier may use submitted text to improve Google products.
- The client falls back across models on 503 "high demand", timeouts and daily-quota 429 answers.
- The user's Claude Pro/Max subscription cannot be used by the app (the API is billed separately).

## Git and GitHub
- Private repository: https://github.com/wamirak80-cmd/Events-Lighthouse (branch main). The user wants the project available in Claude Code from any computer, so commit and push each finished, verified change.
- Commit as the GitHub noreply address 336126248+wamirak80-cmd@users.noreply.github.com, never the user's personal email.
- Reading and changing the code needs only Claude Code; building the Windows app needs the tools under "Build and run".

## Original PC notes
- Drive D (an old Hitachi HDD holding the project and the app) reported "Predictive Failure" on 2026-12-06. Safety copy: C:\Users\LENOVO\Documents\Events_Lighthouse_Backup_20261206.
- Power cuts are frequent and the PC clock comes back wrong after them until Windows syncs it; the app checks its clock against the news servers before analysing.
- Do not click around the GUI while the user is working on the PC.
