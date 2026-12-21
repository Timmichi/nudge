# 2026-12-20: The frame's spring has almost no bounce

Date: 2026-12-20
Decision: The frame's one spring is response 0.34 s, damping 0.92. Was: response 0.42 s, damping 0.82, from the motion prototype. Its small bounce left Today's bottom row (the action bar's pill, the chips, the reminders button) creeping into place after a tab change. The new spring reaches half way about 15 ms sooner and has almost no bounce. In the simulator, the bottom settles back on Today in about 0.41 s (was 0.59 s) and on a list in about 0.35 s (was 0.32 s). Rule: `specs/009-app-chrome`, "Motion".
Founder's words: Tim approved a faster spring for the bottom bar after the tab fade-through (#670), through the coordinator: "yes to a faster spring for the bottom bar".
