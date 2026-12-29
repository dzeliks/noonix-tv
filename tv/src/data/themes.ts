// made by tools/themes.py from themes/themes.json
export interface Theme {
    id: string, name: string, sr: string, two: boolean, c1: string, c2: string, angle: number
    top: string, deep: string, wideTop: string, wideEnd: string, accent: string, soft: string, fill: string
}
export const themes: Theme[] = [
    {"id": "noonix", "name": "Noonix", "sr": "Noonix", "two": true, "c1": "#76254c", "c2": "#3a143d", "angle": 135, "top": "#56173a", "deep": "#160513", "wideTop": "#56173a", "wideEnd": "#160513", "accent": "#f3b4cc", "soft": "#fde8ef", "fill": "#c07c97"},
    {"id": "dark", "name": "Dark", "sr": "Tamno", "two": false, "c1": "#1a1a1a", "c2": "#1a1a1a", "angle": 180, "top": "#1a1a1a", "deep": "#121212", "wideTop": "#181818", "wideEnd": "#101010", "accent": "#c9c9c9", "soft": "#eeeeee", "fill": "#949494"},
    {"id": "oled", "name": "OLED", "sr": "OLED", "two": false, "c1": "#000000", "c2": "#000000", "angle": 180, "top": "#000000", "deep": "#000000", "wideTop": "#000000", "wideEnd": "#000000", "accent": "#c9c9c9", "soft": "#eeeeee", "fill": "#949494"},
    {"id": "dusk", "name": "Dusk", "sr": "Sumrak", "two": false, "c1": "#1f1938", "c2": "#1f1938", "angle": 180, "top": "#1f1938", "deep": "#120f21", "wideTop": "#1b1630", "wideEnd": "#050508", "accent": "#cfbef6", "soft": "#f0ebfd", "fill": "#9b87c5"},
    {"id": "midnight", "name": "Midnight", "sr": "Ponoć", "two": false, "c1": "#14263f", "c2": "#14263f", "angle": 180, "top": "#14263f", "deep": "#0b1424", "wideTop": "#112036", "wideEnd": "#03060a", "accent": "#a5cdfb", "soft": "#e3f0ff", "fill": "#6a97cb"},
    {"id": "lagoon", "name": "Lagoon", "sr": "Laguna", "two": false, "c1": "#0e2e34", "c2": "#0e2e34", "angle": 180, "top": "#0e2e34", "deep": "#08191d", "wideTop": "#0c272d", "wideEnd": "#020708", "accent": "#8ddacf", "soft": "#def4f0", "fill": "#45a69b"},
    {"id": "forest", "name": "Forest", "sr": "Šuma", "two": false, "c1": "#163025", "c2": "#163025", "angle": 180, "top": "#163025", "deep": "#0c1a14", "wideTop": "#132920", "wideEnd": "#030706", "accent": "#9dd9b7", "soft": "#e2f4e9", "fill": "#5ea580"},
    {"id": "plum", "name": "Plum", "sr": "Šljiva", "two": false, "c1": "#381734", "c2": "#381734", "angle": 180, "top": "#381734", "deep": "#1d0d1c", "wideTop": "#2f142c", "wideEnd": "#080408", "accent": "#efb5d3", "soft": "#fbe8f2", "fill": "#bd7c9f"},
    {"id": "wine", "name": "Wine", "sr": "Vino", "two": false, "c1": "#3a1520", "c2": "#3a1520", "angle": 180, "top": "#3a1520", "deep": "#1d0b11", "wideTop": "#31121b", "wideEnd": "#080305", "accent": "#f7b5ba", "soft": "#fee8ea", "fill": "#c57c83"},
    {"id": "ember", "name": "Ember", "sr": "Žar", "two": false, "c1": "#362118", "c2": "#362118", "angle": 180, "top": "#362118", "deep": "#1b110c", "wideTop": "#2d1c14", "wideEnd": "#080503", "accent": "#f2bc99", "soft": "#fcebe0", "fill": "#c0845c"},
    {"id": "graphite", "name": "Graphite", "sr": "Grafit", "two": false, "c1": "#24262c", "c2": "#24262c", "angle": 180, "top": "#24262c", "deep": "#121316", "wideTop": "#1e2025", "wideEnd": "#050506", "accent": "#c0cada", "soft": "#ebeff4", "fill": "#8994a6"},
    {"id": "orchid", "name": "Orchid", "sr": "Orhideja", "two": true, "c1": "#443068", "c2": "#4d1438", "angle": 125, "top": "#332252", "deep": "#190812", "wideTop": "#332252", "wideEnd": "#190812", "accent": "#cfbff6", "soft": "#f0ebfd", "fill": "#9a87c5"},
    {"id": "lavender", "name": "Lavender", "sr": "Lavanda", "two": true, "c1": "#443262", "c2": "#062f54", "angle": 250, "top": "#34234f", "deep": "#030f1d", "wideTop": "#34234f", "wideEnd": "#030f1d", "accent": "#d0bef5", "soft": "#f0ebfd", "fill": "#9c87c4"},
    {"id": "bluehour", "name": "Blue Hour", "sr": "Plavi sat", "two": true, "c1": "#1e3d68", "c2": "#003642", "angle": 140, "top": "#112d54", "deep": "#001216", "wideTop": "#112d54", "wideEnd": "#001216", "accent": "#a8ccfc", "soft": "#e4f0ff", "fill": "#6e96cc"},
    {"id": "periwinkle", "name": "Periwinkle", "sr": "Zimzelen", "two": true, "c1": "#0c4160", "c2": "#21275c", "angle": 235, "top": "#00314d", "deep": "#0a0d1d", "wideTop": "#00314d", "wideEnd": "#0a0d1d", "accent": "#9dd0f6", "soft": "#e1f1fd", "fill": "#5f9bc5"},
    {"id": "rose", "name": "Rose", "sr": "Ruža", "two": true, "c1": "#5f2644", "c2": "#371f55", "angle": 140, "top": "#4b1834", "deep": "#110a1b", "wideTop": "#4b1834", "wideEnd": "#110a1b", "accent": "#f1b5d1", "soft": "#fce8f1", "fill": "#be7c9d"},
    {"id": "mint", "name": "Mint", "sr": "Nana", "two": true, "c1": "#00483d", "c2": "#032e57", "angle": 125, "top": "#00382e", "deep": "#040f1d", "wideTop": "#00382e", "wideEnd": "#040f1d", "accent": "#99d8c9", "soft": "#e1f3ee", "fill": "#58a494"},
    {"id": "garden", "name": "Garden", "sr": "Bašta", "two": true, "c1": "#004749", "c2": "#063814", "angle": 235, "top": "#003638", "deep": "#041206", "wideTop": "#003638", "wideEnd": "#041206", "accent": "#98d6d7", "soft": "#e0f3f3", "fill": "#58a2a3"},
]
