## What's New in MailFlow v5.0.2

### New Features
- Main page filter bar supporting Single, Multiple, File, Resend, Multi-Day Plan, Calendar Date, and Time-of-Day filtering with real-time spinner feedback
- Strict unique-name-first lock for new schedules with automatic Draft saving on close/minimize and automatic cleanup once scheduled

### Changes
- Dynamic Email Limits cap for both Total and All Days (`Total / Account Count`, e.g. `3000 / 4 = 750`) driving Safe, Warning, Full, and Unused thresholds automatically
- Android notification channel flags now encode Sound & Vibration settings so toggles take effect immediately
- Completely separated Single and Multiple recipient inputs; Multiple auto-splits on paste without stealing focus while typing manually

### Improvements
- Zero-lag 120Hz popup open/close by removing per-frame full-screen blur fade compositing
- Clean border-only drag proxy and unfocus-on-drag for Multiple & File recipient reordering
- Automatic overdue dispatch trigger when reconnecting from offline to online
