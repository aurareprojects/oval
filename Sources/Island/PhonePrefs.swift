// GÉNÉRÉ par design/gen.py depuis design/settings.json : ne pas modifier à la main.
// Les réglages du Mac que le téléphone peut lire et changer (message prefs_get / prefs_set), et eux seuls.

enum PhonePrefs {
    static let paths: [String: ReferenceWritableKeyPath<Settings, Bool>] = [
        "nowPlaying": \.nowPlaying,
        "noCompactWaveform": \.noCompactWaveform,
        "hideWhenSourceActive": \.hideWhenSourceActive,
        "hideTitleExtras": \.hideTitleExtras,
        "quickPeek": \.quickPeek,
        "deezerLink": \.deezerLink,
        "oneAtATime": \.oneAtATime,
        "autoResume": \.autoResume,
        "pauseOnMic": \.pauseOnMic,
        "sound": \.sound,
        "brightness": \.brightness,
        "battery": \.battery,
        "lowPowerNotice": \.lowPowerNotice,
        "lowWarning": \.lowWarning,
        "connectivity": \.connectivity,
        "connectivitySound": \.connectivitySound,
        "otherSources": \.otherSources,
        "files": \.files,
        "notifications": \.notifications,
        "closeBanners": \.closeBanners,
        "calendar": \.calendar,
        "calendarSound": \.calendarSound,
        "hourlyChime": \.hourlyChime,
        "calendarColor": \.calendarColor,
        "replaceHud": \.replaceHud,
    ]
}
