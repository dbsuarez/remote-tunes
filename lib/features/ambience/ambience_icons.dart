import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'ambience_models.dart';
import 'ambience_packs.dart';

export 'ambience_packs.dart';

/// The pictures a sound can be given: two icon packs (Game-icons, the usual one, and Phosphor), emoji
/// and Material icons. A choice is kept as text, so it reads the same on the other phone: a pack picture
/// as `game:` or `ph:` and its name, an emoji as `emoji:` and the emoji, a Material icon by its name.
const ambienceEmojiPrefix = 'emoji:';
const ambienceGamePrefix = 'game:';
const ambiencePhosphorPrefix = 'ph:';

/// Every picture of both packs, by kept value, once read; null until then. The ones chosen for the
/// app's sounds are in [ambiencePackArt] and need no reading.
final ambienceEveryArt = ValueNotifier<Map<String, String>?>(null);

Future<void>? _reading;

/// Reads [ambienceEveryArt] from the app's files, once; tried again next time if it fails.
Future<void> loadAmbienceIcons() => _reading ??= _readIcons();

Future<void> _readIcons() async {
  try {
    final all = <String, String>{};
    for (final (prefix, file) in const [(ambienceGamePrefix, 'game'), (ambiencePhosphorPrefix, 'ph')]) {
      // Decoded here: loadString would use another isolate for a file this big.
      final data = await rootBundle.load('assets/icons/$file.json');
      final read = jsonDecode(utf8.decode(Uint8List.sublistView(data))) as Map<String, dynamic>;
      for (final e in read.entries) {
        all['$prefix${e.key}'] = e.value as String;
      }
    }
    ambienceEveryArt.value = all;
  } catch (_) {
    _reading = null;
  }
}

final _packName = RegExp(r'^(game|ph):[a-z0-9-]{1,60}$');

/// Both packs ask to be named wherever their pictures are given out.
const ambiencePackCredit = 'Game-icons by Lorc, Delapouite and contributors (game-icons.net, CC BY 3.0). '
    'Phosphor Icons (phosphoricons.com, MIT).';

bool _licensed = false;

/// Adds the two packs to the app's license page.
void addAmbiencePackLicenses() {
  if (_licensed) return;
  _licensed = true;
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
        ['Game-icons'],
        'Icons made by Lorc, Delapouite and contributors, from https://game-icons.net, under the Creative '
            'Commons Attribution 3.0 license: https://creativecommons.org/licenses/by/3.0/');
    yield const LicenseEntryWithLineBreaks(['Phosphor Icons'], _phosphorLicense);
  });
}

const _phosphorLicense = '''MIT License

Copyright (c) 2020-2024 Phosphor Icons

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.''';

/// Emoji by group, each "picture words".
const ambienceEmoji = <String, List<String>>{
  'Weather and sky': [
    '🌧️ rain cloud', '🌦️ light rain sun', '⛈️ thunderstorm storm', '🌩️ lightning', '⚡ bolt thunder', '☔ umbrella rain',
    '💧 drop water', '💦 splash drops', '❄️ snow flake cold', '🌨️ snowfall', '⛄ snowman', '🌬️ wind blow', '🌪️ tornado',
    '🌫️ fog mist', '☁️ cloud', '⛅ partly cloudy', '☀️ sun', '🌤️ sunny', '🌈 rainbow', '🌙 moon crescent night',
    '🌕 full moon', '🌛 moon face', '⭐ star', '🌟 glowing star', '✨ sparkles', '🌠 shooting star', '🌌 galaxy milky way',
    '🌅 sunrise', '🌇 sunset', '🌃 night city', '☄️ comet', '🪐 planet space',
    '🌡️ thermometer', '🌖 moon', '🌒 crescent moon', '🌚 new moon face', '🌞 sun face', '💨 gust dash',
  ],
  'Water': [
    '🌊 wave ocean sea', '🏖️ beach', '🏝️ island', '⛵ sailboat', '🚤 speedboat', '🛶 canoe', '🚢 ship', '⚓ anchor',
    '🐚 shell', '🫧 bubbles', '⛲ fountain', '🚿 shower', '🛁 bath', '🏊 swim pool', '🤿 diving', '🧊 ice', '🌀 swirl',
  ],
  'Land and plants': [
    '🏞️ national park river', '⛰️ mountain', '🏔️ snowy mountain', '🌋 volcano', '🏜️ desert', '🪨 rock stone cave',
    '🌲 pine tree forest', '🌳 tree', '🌴 palm', '🎋 bamboo', '🌿 herb leaves', '🍃 leaf wind', '🍂 autumn leaves',
    '🍁 maple', '🌾 rice field grass', '🌱 sprout', '🌵 cactus', '🌸 blossom flower', '🌼 daisy', '🌻 sunflower',
    '🌷 tulip', '🌺 hibiscus', '🪷 lotus lake', '🍄 mushroom', '🪵 wood log',
  ],
  'Animals': [
    '🐦 bird', '🐤 chick', '🦉 owl', '🦅 eagle', '🕊️ dove', '🦆 duck', '🦢 swan', '🐓 rooster', '🐔 hen', '🦜 parrot',
    '🐧 penguin', '🦩 flamingo', '🐸 frog swamp', '🦗 cricket', '🐝 bee', '🦋 butterfly', '🐞 ladybug', '🐛 caterpillar',
    '🐜 ant', '🪰 fly', '🦟 mosquito', '🐌 snail', '🐠 fish', '🐟 fish', '🐡 puffer', '🐬 dolphin', '🐳 whale', '🐋 whale',
    '🦈 shark', '🐙 octopus', '🦀 crab', '🦞 lobster', '🐢 turtle', '🐊 crocodile', '🐍 snake', '🦎 lizard', '🦕 dinosaur',
    '🦖 trex dinosaur', '🐶 dog', '🐕 dog', '🐺 wolf', '🦊 fox', '🐱 cat purr', '🐈 cat', '🦁 lion', '🐯 tiger',
    '🐴 horse', '🦄 unicorn', '🐮 cow', '🐷 pig', '🐑 sheep', '🐐 goat', '🐘 elephant', '🦒 giraffe', '🦓 zebra',
    '🐒 monkey', '🐻 bear', '🐼 panda', '🐨 koala', '🐰 rabbit', '🐿️ squirrel', '🦔 hedgehog', '🐭 mouse', '🦇 bat',
    '🐾 paw',
    '🦥 sloth', '🦦 otter', '🦫 beaver', '🦭 seal', '🐆 leopard', '🐫 camel', '🦘 kangaroo', '🦌 deer', '🐗 boar', '🐹 hamster', '🦤 dodo', '🐦‍⬛ blackbird crow', '🪿 goose', '🐜 ants', '🪲 beetle', '🕷️ spider', '🪱 worm', '🪼 jellyfish',
  ],
  'Fire and places': [
    '🔥 fire campfire', '🕯️ candle', '🏕️ camping', '⛺ tent', '🪔 lamp', '🏮 lantern', '🏠 house home', '🛖 hut cabin',
    '🏡 garden house', '🏰 castle', '⛩️ shrine temple', '🛕 temple', '⛪ church', '🏙️ city', '🌉 bridge night',
    '🎡 ferris wheel', '🎠 carousel', '🛝 playground', '🏫 school', '☕ coffee cafe', '🍵 tea', '🫖 kettle teapot',
    '🍳 cooking', '📚 books library', '🕰️ clock', '⏰ alarm clock',
  ],
  'Travel and machines': [
    '🚗 car ride', '🚙 car', '🚕 taxi', '🚌 bus', '🚚 truck', '🚜 tractor', '🚂 train steam', '🚆 train', '🚇 subway',
    '✈️ airplane', '🚁 helicopter', '🚀 rocket space', '🛸 ufo', '🚲 bicycle', '🌀 fan', '🧺 laundry', '🧹 broom',
    '💻 computer', '📻 radio', '⌨️ keyboard',
  ],
  'Sleep and play': [
    '😴 sleep', '💤 zzz sleeping', '🛌 bed', '🛏️ bedroom', '👶 baby', '🧒 child', '🤱 mother', '🧸 teddy bear toy',
    '🪀 yoyo', '🪁 kite', '🎈 balloon', '🎀 ribbon', '🎁 gift', '🧩 puzzle', '🎨 paint', '🖍️ crayon', '🪆 doll',
    '🤖 robot', '👻 ghost', '🧚 fairy', '🧜 mermaid', '🐉 dragon', '👑 crown', '💖 heart', '❤️ heart', '💙 blue heart',
    '💜 purple heart', '🙏 pray', '🧘 meditate calm', '😊 happy', '🥰 love',
    '🌜 moon face goodnight', '🧦 socks', '🎪 circus tent', '⚽ ball', '🎯 target', '🫶 heart hands', '🍼 baby bottle', '🧁 cupcake',
  ],
  'Music': [
    '🎵 note music', '🎶 notes', '🎼 score', '🎹 piano', '🎸 guitar', '🎻 violin', '🪕 banjo', '🎺 trumpet', '🎷 saxophone',
    '🪈 flute', '🥁 drum', '🪘 long drum', '🔔 bell', '🎐 wind chime', '🎤 microphone sing', '🎧 headphones',
  ],
};

/// Line icons by group, by name.
const _weatherIcons = <String, IconData>{
  'drop': Icons.water_drop_rounded,
  'drizzle': Icons.grain_rounded,
  'storm': Icons.thunderstorm_rounded,
  'bolt': Icons.bolt_rounded,
  'cloud': Icons.cloud_rounded,
  'cloud-open': Icons.cloud_queue_rounded,
  'foggy': Icons.foggy,
  'umbrella': Icons.umbrella_rounded,
  'snow': Icons.ac_unit_rounded,
  'snowing': Icons.snowing,
  'wind': Icons.air_rounded,
  'windmill': Icons.wind_power_rounded,
  'cyclone': Icons.cyclone_rounded,
  'tornado': Icons.tornado_rounded,
  'sun': Icons.wb_sunny_rounded,
  'bright': Icons.light_mode_rounded,
  'sunset': Icons.wb_twilight_rounded,
  'cloudy-sun': Icons.wb_cloudy_rounded,
  'moon': Icons.nightlight_round,
  'night': Icons.dark_mode_rounded,
  'bedtime': Icons.bedtime_rounded,
  'stars': Icons.auto_awesome_rounded,
  'star': Icons.star_rounded,
  'planet': Icons.public_rounded,
  'thermostat': Icons.thermostat_rounded,
  'flood': Icons.flood_rounded,
};

const _waterIcons = <String, IconData>{
  'waves': Icons.waves_rounded,
  'river': Icons.water_rounded,
  'water-damage': Icons.water_damage_rounded,
  'pool': Icons.pool_rounded,
  'boat': Icons.sailing_rounded,
  'ship': Icons.directions_boat_rounded,
  'kayak': Icons.kayaking_rounded,
  'surf': Icons.surfing_rounded,
  'dive': Icons.scuba_diving_rounded,
  'beach': Icons.beach_access_rounded,
  'shower': Icons.shower_rounded,
  'bath': Icons.bathtub_rounded,
  'bubbles': Icons.bubble_chart_rounded,
  'anchor': Icons.anchor_rounded,
  'tsunami': Icons.tsunami_rounded,
};

const _natureIcons = <String, IconData>{
  'landscape': Icons.landscape_rounded,
  'mountain': Icons.terrain_rounded,
  'filter-hdr': Icons.filter_hdr_rounded,
  'volcano': Icons.volcano_rounded,
  'tree': Icons.park_rounded,
  'forest': Icons.forest_rounded,
  'nature-walk': Icons.nature_people_rounded,
  'grass': Icons.grass_rounded,
  'yard': Icons.yard_rounded,
  'flower': Icons.local_florist_rounded,
  'vintage-flower': Icons.filter_vintage_rounded,
  'leaf': Icons.eco_rounded,
  'compost': Icons.compost_rounded,
  'nature': Icons.emoji_nature_rounded,
  'paw': Icons.pets_rounded,
  'rabbit': Icons.cruelty_free_rounded,
  'bird': Icons.flutter_dash,
  'bug': Icons.bug_report_rounded,
  'hive': Icons.hive_rounded,
  'egg': Icons.egg_rounded,
};

const _placeIcons = <String, IconData>{
  'fire': Icons.local_fire_department_rounded,
  'fireplace': Icons.fireplace_rounded,
  'candle': Icons.candlestick_chart_rounded,
  'lamp': Icons.light_rounded,
  'bulb': Icons.lightbulb_rounded,
  'home': Icons.home_rounded,
  'cottage': Icons.cottage_rounded,
  'cabin': Icons.cabin_rounded,
  'house': Icons.house_rounded,
  'castle': Icons.castle_rounded,
  'church': Icons.church_rounded,
  'temple': Icons.temple_buddhist_rounded,
  'city': Icons.location_city_rounded,
  'apartment': Icons.apartment_rounded,
  'school': Icons.school_rounded,
  'library': Icons.local_library_rounded,
  'book': Icons.menu_book_rounded,
  'cafe': Icons.local_cafe_rounded,
  'tea': Icons.emoji_food_beverage_rounded,
  'kitchen': Icons.kitchen_rounded,
  'store': Icons.storefront_rounded,
  'attractions': Icons.attractions_rounded,
  'playground': Icons.park_outlined,
  'camp': Icons.holiday_village_rounded,
  'clock': Icons.access_time_filled_rounded,
  'hourglass': Icons.hourglass_bottom_rounded,
};

const _machineIcons = <String, IconData>{
  'car': Icons.directions_car_rounded,
  'bus': Icons.directions_bus_rounded,
  'truck': Icons.local_shipping_rounded,
  'train': Icons.train_rounded,
  'tram': Icons.tram_rounded,
  'plane': Icons.flight_rounded,
  'rocket': Icons.rocket_launch_rounded,
  'bike': Icons.pedal_bike_rounded,
  'motorbike': Icons.two_wheeler_rounded,
  'tractor': Icons.agriculture_rounded,
  'laundry': Icons.local_laundry_service_rounded,
  'vacuum': Icons.cleaning_services_rounded,
  'air-conditioner': Icons.heat_pump_rounded,
  'microwave': Icons.microwave_rounded,
  'computer': Icons.computer_rounded,
  'keyboard': Icons.keyboard_rounded,
  'radio': Icons.radio_rounded,
  'tv': Icons.tv_rounded,
};

const _restIcons = <String, IconData>{
  'bed': Icons.bed_rounded,
  'king-bed': Icons.king_bed_rounded,
  'crib': Icons.crib_rounded,
  'chair': Icons.chair_rounded,
  'baby': Icons.child_care_rounded,
  'child': Icons.child_friendly_rounded,
  'family': Icons.family_restroom_rounded,
  'toy': Icons.toys_rounded,
  'toy-blocks': Icons.extension_rounded,
  'robot': Icons.smart_toy_rounded,
  'games': Icons.sports_esports_rounded,
  'cake': Icons.cake_rounded,
  'celebrate': Icons.celebration_rounded,
  'gift': Icons.card_giftcard_rounded,
  'palette': Icons.palette_rounded,
  'brush': Icons.brush_rounded,
  'heart': Icons.favorite_rounded,
  'hands': Icons.volunteer_activism_rounded,
  'smile': Icons.sentiment_very_satisfied_rounded,
  'face': Icons.face_rounded,
  'spa': Icons.spa_rounded,
  'calm': Icons.self_improvement_rounded,
  'mind': Icons.psychology_rounded,
  'shield': Icons.shield_moon_rounded,
};

const _musicIcons = <String, IconData>{
  'note': Icons.music_note_rounded,
  'queue-music': Icons.queue_music_rounded,
  'library-music': Icons.library_music_rounded,
  'piano': Icons.piano_rounded,
  'bell': Icons.notifications_rounded,
  'chime': Icons.doorbell_rounded,
  'mic': Icons.mic_rounded,
  'headphones': Icons.headphones_rounded,
  'speaker': Icons.speaker_rounded,
  'album': Icons.album_rounded,
  'noise': Icons.graphic_eq_rounded,
  'surround': Icons.surround_sound_rounded,
  'voice': Icons.record_voice_over_rounded,
  'hearing': Icons.hearing_rounded,
};

const ambienceIconGroups = <String, Map<String, IconData>>{
  'Weather and sky': _weatherIcons,
  'Water': _waterIcons,
  'Land and animals': _natureIcons,
  'Fire and places': _placeIcons,
  'Travel and machines': _machineIcons,
  'Sleep and play': _restIcons,
  'Music': _musicIcons,
};

/// Every line icon by name.
const ambienceIconLibrary = <String, IconData>{
  ..._weatherIcons,
  ..._waterIcons,
  ..._natureIcons,
  ..._placeIcons,
  ..._machineIcons,
  ..._restIcons,
  ..._musicIcons,
};

/// The picture each of the app's own sounds has until another is chosen.
const ambienceDefaultPictures = <String, String>{
  'rain': 'game:raining',
  'umbrella': 'game:umbrella',
  'thunder': 'game:lightning-storm',
  'light-rain': 'game:raining',
  'heavy-rain': 'game:heavy-rain',
  'distant-thunder': 'game:heavy-lightning',
  'tent': 'game:camping-tent',
  'window': 'game:window',
  'roof': 'game:house',
  'urban-rain': 'game:modern-city',
  'rain-on-leaves': 'game:leaf-swirl',
  'rainforest': 'game:monstera-leaf',
  'calm-waves': 'game:waves',
  'ocean': 'game:big-wave',
  'seagulls': 'game:seagull',
  'scuba-diver': 'game:diving-helmet',
  'dolphins': 'game:dolphin',
  'sailboat': 'game:sailboat',
  'whale': 'game:sperm-whale',
  'foghorn': 'game:lighthouse',
  'harbor': 'game:anchor',
  'rough-ocean': 'game:wave-crest',
  'ferry': 'game:cargo-ship',
  'ship-cabin': 'game:ship-wheel',
  'river': 'game:river',
  'stream': 'game:water-drop',
  'creek': 'game:stone-pile',
  'waterfall': 'game:waterfall',
  'water-drops': 'game:droplet-splash',
  'canoe': 'game:canoe',
  'snowmelt': 'game:melting-ice-cube',
  'snow': 'game:snowflake-1',
  'frozen-stream': 'game:snowman',
  'wind': 'game:falling-leaf',
  'strong-wind': 'game:tornado',
  'mountain': 'game:mountain-cave',
  'under-the-door': 'game:door',
  'trees': 'game:forest',
  'bamboo': 'game:bamboo',
  'flag': 'game:flying-flag',
  'dunes': 'game:desert',
  'desert': 'game:cactus',
  'oil-stove': 'game:lantern',
  'campfire': 'game:campfire',
  'fireplace': 'game:fireplace',
  'crickets': 'game:cricket',
  'grasshoppers': 'game:high-grass',
  'owls': 'game:owl',
  'wolves': 'game:wolf-howl',
  'loon': 'game:swan',
  'frogs': 'game:frog',
  'coyote': 'game:hyena-head',
  'coqui-frog': 'game:frog',
  'whippoorwill': 'game:moon',
  'night-forest': 'game:pine-tree',
  'train-cabin': 'game:subway-train',
  'jungle': 'game:monkey',
  'birds': 'game:hummingbird',
  'blackbirds': 'game:raven',
  'nightingale': 'game:musical-notes',
  'swallows': 'game:hummingbird',
  'turtledove': 'game:dove',
  'eagle': 'game:eagle-head',
  'crows': 'game:crow-dive',
  'farm': 'game:farm-tractor',
  'cowbells': 'game:ringing-bell',
  'sheep': 'game:sheep',
  'horse': 'game:horse-head',
  'ducks': 'game:duck',
  'cicadas': 'game:fly',
  'train-horn': 'game:steam-locomotive',
  'cow': 'game:cow',
  'musician': 'game:microphone',
  'coffee-shop': 'game:coffee-cup',
  'fountain': 'game:water-fountain',
  'children': 'game:kite',
  'traffic': 'game:city-car',
  'subway': 'game:subway-train',
  'road-work': 'game:traffic-cone',
  'train-station': 'game:railway',
  'market': 'game:shopping-cart',
  'fan': 'game:computer-fan',
  'air-conditioner': 'game:thermometer-cold',
  'hairdryer': 'game:wind-slap',
  'vacuum-cleaner': 'game:vacuum-cleaner',
  'cat-purring': 'game:cat',
  'shower': 'game:shower',
  'washing-machine': 'game:washing-machine',
  'jacuzzi': 'game:boiling-bubbles',
  'fridge': 'game:fridge',
  'grandfather-clock': 'game:cuckoo-clock',
  'gas-stove': 'game:gas-stove',
  'heater': 'game:thermometer-hot',
  'aquarium': 'game:tropical-fish',
  'coffee-pot': 'game:coffee-pot',
  'pocket-watch': 'game:pocket-watch',
  'koi-pond': 'game:school-of-fish',
  'tsukubai': 'game:bamboo-fountain',
  'water-flow': 'game:water-drop',
  'broom': 'game:broom',
  'rake': 'game:maple-leaf',
  'shishi-odoshi': 'game:bamboo-fountain',
  'tea-ceremony': 'game:teapot',
  'white-noise': 'game:tv',
  'pink-noise': 'game:fluffy-cloud',
  'brown-noise': 'game:volcano',
  'green-noise': 'game:monstera-leaf',
  'blue-noise': 'game:waterfall',
  'gray-noise': 'game:fog',
  'beat-deep-sleep': 'game:galaxy',
  'beat-sleep': 'game:night-sleep',
  'beat-relaxation': 'game:leaf-swirl',
  'beat-calm': 'game:dove',
  'beat-meditation': 'game:meditation',
  'beat-intuition': 'game:crystal-ball',
  'beat-creativity': 'game:palette',
  'beat-focus': 'game:third-eye',
  'beat-alert': 'game:heavy-lightning',
  'solfeggio-174': 'game:stone-pile',
  'solfeggio-285': 'game:sprout',
  'solfeggio-396': 'game:air-balloon',
  'solfeggio-417': 'game:butterfly',
  'solfeggio-528': 'game:scales',
  'solfeggio-639': 'game:hearts',
  'solfeggio-741': 'game:chat-bubble',
  'solfeggio-852': 'game:third-eye',
  'solfeggio-963': 'game:crown',
  'iso-deep-sleep': 'game:moon',
  'iso-sleep': 'game:bed',
  'iso-relax': 'game:sun-cloud',
  'iso-focus': 'game:brain',
  'iso-high-focus': 'game:rocket',
  'journey-build': 'game:sun-cloud',
  'journey-deep-dive': 'game:big-wave',
  'journey-quick-spark': 'game:rocket',
  'journey-wind-down': 'game:moon',
  'journey-feel-sleep': 'game:night-sleep',
  'journey-feel-deep-rest': 'game:bed',
  'journey-feel-calm': 'game:lotus',
  'journey-feel-relax': 'game:coffee-cup',
  'journey-feel-meditate': 'game:meditation',
  'journey-feel-warm': 'game:hearts',
  'journey-feel-creative': 'game:palette',
  'journey-feel-uplift': 'game:air-balloon',
  'journey-feel-focus': 'game:brain',
  'journey-feel-bright': 'game:sparkles',
  'journey-feel-energise': 'game:hummingbird',
  'piano': 'game:piano-keys',
  'guitar': 'game:guitar',
  'violin': 'game:violin',
  'harp': 'game:harp',
  'flute': 'game:flute',
  'sax': 'game:saxophone',
  'native-flute': 'game:pan-flute',
  'quiet-time': 'game:night-sky',
  'tranquility': 'game:dove',
  'dreamy': 'game:thought-bubble',
  'serenity': 'game:meditation',
  'miracle-tone': 'game:sparkles',
  'bowls': 'game:gong',
  'gong': 'game:gong',
  'bells': 'game:ringing-bell',
  'om': 'game:lotus',
  'traditional-flute': 'game:bamboo',
  'didgeridoo': 'game:ocarina',
  'chimes': 'game:ringing-bell',
  'guzheng': 'game:lyre',
  'temple': 'game:pagoda',
  'sitar': 'game:banjo',
  'taiko': 'game:drum',
  'shamisen': 'game:banjo',
  'chalks': 'game:pencil',
  'paint-brush': 'game:paint-brush',
  'pencil': 'game:pencil',
  'brushing-hair': 'game:comb',
  'washing-hair': 'game:soap',
  'voice': 'game:public-speaker',
  'book': 'game:open-book',
  'slime': 'game:droplet-splash',
  'scrubbing': 'game:soap',
  'steps-in-the-snow': 'game:boot-prints',
  'cycling-on-gravel': 'game:dutch-bike',
  'boiling-water': 'game:camp-cooking-pot',
};

/// The picture a sound shows: the one chosen, else its usual one.
String ambienceIconName(AmbienceSound s) {
  final chosen = s.icon;
  if (chosen != null) {
    if (ambienceIconLibrary.containsKey(chosen) || _packName.hasMatch(chosen)) return chosen;
    if (chosen.startsWith(ambienceEmojiPrefix) && chosen.length > ambienceEmojiPrefix.length && chosen.length < 40) return chosen;
  }
  final usual = ambienceDefaultPictures[s.id];
  if (usual != null) return usual;
  return s.category == ambienceEnvironmentCategory ? 'game:forest' : 'game:musical-notes';
}

/// Draws a picture by name. [color] is for icons (emoji keep their own); [faded] shows it is not ready
/// yet.
class AmbiencePicture extends StatelessWidget {
  const AmbiencePicture(this.name, {super.key, this.size = 30, this.color, this.faded = false});

  final String name;
  final double size;
  final Color? color;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    if (name.startsWith(ambienceEmojiPrefix)) {
      return Opacity(
        opacity: faded ? 0.35 : 1,
        child: Text(
          name.substring(ambienceEmojiPrefix.length),
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontSize: size, height: 1.1),
        ),
      );
    }
    var c = color ?? IconTheme.of(context).color;
    if (faded) c = c?.withValues(alpha: 0.35);
    final art = ambiencePackArt[name];
    if (art != null) return _drawing(context, art, c);
    if (_packName.hasMatch(name)) {
      return ValueListenableBuilder(
        valueListenable: ambienceEveryArt,
        builder: (context, every, _) {
          if (every == null) {
            loadAmbienceIcons();
            return SizedBox.square(dimension: size);
          }
          final found = every[name];
          return found != null ? _drawing(context, found, c) : Icon(Icons.music_note_rounded, size: size, color: c);
        },
      );
    }
    return Icon(ambienceIconLibrary[name] ?? Icons.music_note_rounded, size: size, color: c);
  }

  Widget _drawing(BuildContext context, String art, Color? c) {
    final box = name.startsWith(ambiencePhosphorPrefix) ? 256 : 512;
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $box $box">$art</svg>',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(c ?? Theme.of(context).colorScheme.onSurface, BlendMode.srcIn),
    );
  }
}
