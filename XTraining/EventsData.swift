// 比赛数据（从网页版 lib/events.js 搬过来，手动维护，过期的自动不显示）
let eventsJSON = #"""
[
 {
  "id": "hj-nj-q",
  "date": "2026-11-07",
  "name": "寰际自然资格赛",
  "city": "南京",
  "org": "寰际",
  "level": "资格赛",
  "divs": "自然健美各组",
  "desc": "寰际旗下的自然健美资格赛，选手需要通过药检。各组别成绩好的选手能拿到自然职业赛的参赛资格，是业余选手冲职业卡的第一步。",
  "dy": "寰际自然资格赛 南京",
  "url": "https://open.musclegame.cn/events/694fef561e9b3ae633aea519",
  "time": "09:00",
  "est": true
 },
 {
  "id": "mega-gz",
  "date": "2026-11-09",
  "end": "2026-11-11",
  "name": "MEGA 健美奖金联赛 经典赛",
  "city": "广州",
  "org": "MEGA",
  "level": "奖金赛",
  "divs": "健美、健体各组",
  "desc": "MEGA 健美奖金联赛的经典赛，连比三天，设健美、健体等多个组别，按名次发奖金。地点在广州白云区通利国际旗舰展馆，11 月 11 日安排了上色（人体彩绘）。",
  "dy": "MEGA健美奖金联赛",
  "url": "https://open.musclegame.cn/events/6a913b235bc36490a5f0072e",
  "time": "09:30",
  "est": true
 },
 {
  "id": "gl-zh",
  "date": "2026-11-22",
  "name": "环球中国珠海职业赛",
  "city": "珠海",
  "org": "环球",
  "level": "IFBB 职业赛",
  "divs": "古典健体",
  "desc": "IFBB Pro League 认证的职业赛，只设古典健体一个组别，都是职业选手。职业赛的冠军通常能拿到奥赛（Olympia）的参赛资格。",
  "dy": "环球中国珠海职业赛",
  "url": "https://www.ifbbpro.com/competition/2022-global-classic-zhuhai-pro/",
  "time": "10:00",
  "est": true,
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Junbao Luo",
     "Wen Hsin Huang",
     "Ding Tao"
    ]
   },
   {
    "d": "Fit Model",
    "t": [
     "Min Jeong Myeong",
     "Ying Liu",
     "Kaizhen Lin"
    ]
   }
  ]
 },
 {
  "id": "hj-hz-nat",
  "date": "2026-11-29",
  "name": "寰际中国自然职业赛 · 杭州站",
  "city": "杭州",
  "org": "寰际",
  "level": "IFBB 自然职业赛",
  "divs": "古典健体、比基尼、Fit Model",
  "desc": "寰际在杭州办的 IFBB 自然职业赛，选手都要通过药检，设古典健体、比基尼和 Fit Model 组。适合关注自然健美的人看。",
  "dy": "寰际中国自然职业赛 杭州",
  "url": "https://www.ifbbpro.com/schedule/",
  "time": "10:00",
  "est": true,
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Jiajun Ye",
     "Matt Butale",
     "Hainan Xiao"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Chien Hsin Chen",
     "Yirun Fang",
     "Jun Zhang"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Alum Cheung",
     "Flora Wang",
     "Lin Qi"
    ]
   },
   {
    "d": "Fit Model",
    "t": [
     "Yaohuan Li",
     "Hui Wu",
     "Xiaoqing Huang"
    ]
   }
  ]
 },
 {
  "id": "hj-hz-pro",
  "date": "2026-11-29",
  "name": "寰际中国职业赛 · 杭州站",
  "city": "杭州",
  "org": "寰际",
  "level": "IFBB 职业赛",
  "divs": "古典健体、男子健体",
  "desc": "寰际杭州站职业赛，古典健体和男子健体的国内外职业选手同场。冠军通常能拿到奥赛资格，是年底冲奥赛的重要一站。",
  "dy": "寰际中国职业赛 杭州站",
  "url": "https://www.ifbbpro.com/schedule/",
  "time": "10:00",
  "est": true,
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Gao Jian",
     "Xu Ji",
     "Kai Liu"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Carlos Asiedu Ocran",
     "Joshua Eng Cherng Shin",
     "Xiaojie Gu"
    ]
   }
  ]
 },
 {
  "id": "hj-bj-q",
  "date": "2026-12-11",
  "end": "2026-12-12",
  "name": "寰际星耀资格赛 · 北京站",
  "city": "北京",
  "org": "寰际",
  "level": "资格赛",
  "divs": "各组别",
  "desc": "寰际星耀资格赛北京站，连比两天，各组别都有。成都站资格赛也挪到 12 月 12 日在这里一起比，成绩好的选手能拿到职业赛资格。",
  "dy": "寰际星耀资格赛 北京",
  "url": "https://open.musclegame.cn/events/694fee371e9b3ae633ae9aa7",
  "time": "09:00",
  "est": true
 },
 {
  "id": "hj-bj-pro",
  "date": "2026-12-13",
  "name": "寰际中国职业赛 · 北京站",
  "city": "北京",
  "org": "寰际",
  "level": "IFBB 职业赛",
  "divs": "古典健体、男子健体、形体、比基尼、Fit Model",
  "desc": "寰际年底压轴的职业赛，设古典健体、男子健体、形体、比基尼四个组别，国内外职业选手同场，冠军冲奥赛资格。",
  "dy": "寰际中国职业赛 北京站",
  "url": "https://open.musclegame.cn/events/694ff3091e9b3ae633aec6a9",
  "time": "10:00",
  "est": true,
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Wen Hsin Huang",
     "Jarek Crew",
     "Jun Lang Han"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Carlos Asiedu Ocran",
     "Mengyi Liu",
     "Khrisna Purnama Putra"
    ]
   },
   {
    "d": "形体",
    "t": [
     "Xinyu Chen",
     "Polina Polyanskaya",
     "Darya Lehchakova"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Cynthia Chen",
     "Yana Kuznetsova",
     "Wu Bi"
    ]
   },
   {
    "d": "Fit Model",
    "t": [
     "Misty Yang",
     "Hui Wu",
     "Ying Liu"
    ]
   }
  ]
 },
 {
  "id": "kuwait",
  "date": "2026-11-06",
  "end": "2026-11-07",
  "name": "科威特职业赛",
  "en": "Kuwait Pro",
  "city": "科威特城",
  "country": "科威特",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体、男子健体",
  "desc": "IFBB Pro League 职业赛（Kuwait Pro），在科威特科威特城举办，设古典健体、男子健体组。各组冠军通常能拿到奥赛资格。",
  "dy": "Kuwait Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world",
  "tz": 3,
  "lt": "10:00"
 },
 {
  "id": "lv-karr",
  "date": "2026-11-07",
  "name": "拉斯维加斯职业赛",
  "en": "Steve Karr Las Vegas Pro",
  "city": "拉斯维加斯",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "212 健美、古典健体、男子健体、女子健美、女子体格",
  "desc": "IFBB Pro League 职业赛（Steve Karr Las Vegas Pro），在美国拉斯维加斯举办，设212 健美、古典健体、男子健体、女子健美、女子体格组。在奥赛的老家拉斯维加斯办，组别很全。各组冠军通常能拿到奥赛资格。",
  "dy": "Steve Karr Las Vegas Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-steve-karr-las-vegas-classic-pro/",
  "region": "world",
  "tz": -8,
  "lt": "10:00",
  "res": [
   {
    "d": "212 健美",
    "t": [
     "Shaun Clarida",
     "Santiago Almazan",
     "Hang Niu"
    ]
   },
   {
    "d": "古典健体",
    "t": [
     "Robert Timms",
     "Daniel Fabode",
     "Zavier Steward"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Deandre Johnson",
     "Dmitrii Petrov",
     "Hussein Akancan"
    ]
   },
   {
    "d": "女子健美",
    "t": [
     "Nadia Capotosto",
     "Carmen Tocheniuk",
     "Marilyn Yee"
    ]
   },
   {
    "d": "女子体格",
    "t": [
     "Natalia Abraham Coelho",
     "Maria Barba",
     "Brittany Herrera"
    ]
   },
   {
    "d": "Fit Model",
    "t": [
     "Emily Chanel",
     "Lindsey Tucker-Broussard",
     "Carla Andrea Reyes Vargas"
    ]
   }
  ]
 },
 {
  "id": "eastcoast",
  "date": "2026-11-07",
  "name": "东海岸职业赛",
  "en": "East Coast Pro",
  "city": "新泽西",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健体、比基尼",
  "desc": "IFBB Pro League 职业赛（East Coast Pro），在美国新泽西举办，设男子健体、比基尼组。各组冠军通常能拿到奥赛资格。",
  "dy": "East Coast Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-east-coast-pro/",
  "region": "world",
  "tz": -5,
  "lt": "10:00",
  "res": [
   {
    "d": "男子健体",
    "t": [
     "Jordan Clark",
     "Diogo Basaglia",
     "Daivion Shepherd"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Savannah Watchman",
     "Mahsa Akbarimehr",
     "Cindy Lam"
    ]
   }
  ]
 },
 {
  "id": "chatt",
  "date": "2026-11-07",
  "name": "查塔努加冠军之夜",
  "en": "Chattanooga Night of Champions Pro",
  "city": "查塔努加",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "女子健身",
  "desc": "IFBB Pro League 职业赛（Chattanooga Night of Champions Pro），在美国查塔努加举办，设女子健身组。各组冠军通常能拿到奥赛资格。",
  "dy": "Chattanooga Night of Champions Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-chattanooga-night-of-champions-pro/",
  "region": "world",
  "tz": -5,
  "lt": "10:00",
  "res": [
   {
    "d": "女子健身",
    "t": [
     "Jaclyn Baker",
     "Amber Steffen",
     "Andrea Glass"
    ]
   },
   {
    "d": "健康身材",
    "t": [
     "Rosemary Rodriguez",
     "Guadalupe Concepcion Meza Saldana",
     "Bre Bailey"
    ]
   }
  ]
 },
 {
  "id": "nz",
  "date": "2026-11-07",
  "name": "新西兰职业赛（奥克兰）",
  "en": "Moe's Muscles Pro",
  "city": "奥克兰",
  "country": "新西兰",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体",
  "desc": "IFBB Pro League 职业赛（New Zealand Pro），在新西兰举办，设古典健体组。各组冠军通常能拿到奥赛资格。",
  "dy": "New Zealand Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-moes-muscles-pro/",
  "region": "world",
  "tz": 13,
  "lt": "10:00",
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Terrence Teo Kok Hua",
     "Harrison Booth",
     "Yanwen Huang Huang"
    ]
   }
  ]
 },
 {
  "id": "romania",
  "date": "2026-11-07",
  "end": "2026-11-08",
  "name": "罗马尼亚肌肉节职业赛",
  "en": "Romania Muscle Fest Pro",
  "city": "罗马尼亚",
  "country": "罗马尼亚",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健美、212 健美、古典健体、男子健体、女子健美、形体、女子体格、比基尼",
  "desc": "IFBB Pro League 职业赛（Romania Muscle Fest Pro），在罗马尼亚举办，设男子健美、212 健美、古典健体、男子健体、女子健美、形体、女子体格、比基尼组。欧洲规模最大的职业赛之一，男女全部组别都有。各组冠军通常能拿到奥赛资格。",
  "dy": "Romania Muscle Fest Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world",
  "tz": 2,
  "lt": "10:00"
 },
 {
  "id": "fitpira",
  "date": "2026-11-07",
  "end": "2026-11-08",
  "name": "巴西 Fitpira 职业赛",
  "en": "Muscle Contest Fitpira Pro",
  "city": "皮拉西卡巴",
  "country": "巴西",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体、男子健体、比基尼",
  "desc": "IFBB Pro League 职业赛（Muscle Contest Fitpira Pro），在巴西皮拉西卡巴举办，设古典健体、男子健体、比基尼组。各组冠军通常能拿到奥赛资格。",
  "dy": "Muscle Contest Fitpira Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-musclecontet-fitpira-pro/",
  "region": "world",
  "tz": -3,
  "lt": "10:00",
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Junior Javorski",
     "Livingstone Livinho",
     "Eiton Freitas Nascimento"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Kaique Santos",
     "Vincius Mateus Viera Lima",
     "William Aguiar Amorim"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Nivea Campos",
     "Bruna Toigo",
     "Brenda Iracema"
    ]
   }
  ]
 },
 {
  "id": "weider-nat",
  "date": "2026-11-13",
  "end": "2026-11-15",
  "name": "本·韦德自然职业赛",
  "en": "Ben Weider Natural Pro",
  "city": "亚历山德里亚",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健美、古典健体、男子健体、女子健身、形体、女子体格、比基尼",
  "desc": "IFBB Pro League 自然职业赛（Ben Weider Natural Pro），在美国亚历山德里亚举办，设男子健美、古典健体、男子健体、女子健身、形体、女子体格、比基尼组。以 IFBB 创始人本·韦德命名的自然职业赛，选手要通过药检。",
  "dy": "Ben Weider Natural Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-ben-weider-natural-pro/",
  "region": "world",
  "tz": -5,
  "lt": "10:00",
  "res": [
   {
    "d": "男子健美",
    "t": [
     "Yeong Hong Chua",
     "Songyoung Jung"
    ]
   },
   {
    "d": "古典健体",
    "t": [
     "Prosper Nwafor",
     "Hanjin Choi",
     "Sha'meir Coleman-Smith"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Naoya Amano",
     "Joshua Atease",
     "Chien Hsin Chen"
    ]
   },
   {
    "d": "女子健身",
    "t": [
     "Nikolett Szabo",
     "Martina Bianchini",
     "Zuzanna Paterek"
    ]
   },
   {
    "d": "形体",
    "t": [
     "Dekel Quant",
     "Daniella Means",
     "Felecia Harris"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Megan D'ginto",
     "Jessica Mclaughlin",
     "Marissa Gorjizadeh"
    ]
   },
   {
    "d": "女子体格",
    "t": [
     "Trisha Pollydore",
     "Cheyenne Tinnell",
     "Janessa Roy"
    ]
   },
   {
    "d": "健康身材",
    "t": [
     "Maria Rita Penteado",
     "Farrah Altidor",
     "Yeying Lin"
    ]
   },
   {
    "d": "Fit Model",
    "t": [
     "Ebony Alvarado",
     "Regina Perez",
     "Brooke Kelly"
    ]
   }
  ]
 },
 {
  "id": "kc",
  "date": "2026-11-14",
  "name": "堪萨斯城职业赛",
  "en": "KC Pro",
  "city": "堪萨斯城",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体、比基尼",
  "desc": "IFBB Pro League 职业赛（KC Pro），在美国堪萨斯城举办，设古典健体、比基尼组。各组冠军通常能拿到奥赛资格。",
  "dy": "KC Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-kc-pro/",
  "region": "world",
  "tz": -6,
  "lt": "10:00",
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Junior Javorski",
     "Daniel Fabode",
     "Dominic Carter"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Iulia Baba",
     "Monique Jansen Van Vuuren",
     "Cindy Lam"
    ]
   }
  ]
 },
 {
  "id": "irongames",
  "date": "2026-11-14",
  "name": "钢铁竞技职业赛",
  "en": "Iron Games Pro",
  "city": "圣地亚哥",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健体",
  "desc": "IFBB Pro League 职业赛（Iron Games Pro），在美国圣地亚哥举办，设男子健体组。各组冠军通常能拿到奥赛资格。",
  "dy": "Iron Games Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-irongames-pro/",
  "region": "world",
  "tz": -8,
  "lt": "10:00",
  "res": [
   {
    "d": "男子健体",
    "t": [
     "Carlos Deoliveira",
     "Jordan Clark",
     "Deandre Johnson"
    ]
   }
  ]
 },
 {
  "id": "juizdefora",
  "date": "2026-11-14",
  "name": "巴西 Juiz de Fora 职业赛",
  "en": "Muscle Contest Juiz de Fora Pro",
  "city": "茹伊斯迪福拉",
  "country": "巴西",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健体、女子体格",
  "desc": "IFBB Pro League 职业赛（Muscle Contest Juiz de Fora Pro），在巴西茹伊斯迪福拉举办，设男子健体、女子体格组。各组冠军通常能拿到奥赛资格。",
  "dy": "Muscle Contest Juiz de Fora Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-luciano-cruz-juiz-de-fora-pro/",
  "region": "world",
  "tz": -3,
  "lt": "10:00",
  "res": [
   {
    "d": "男子健体",
    "t": [
     "Kaique Santos",
     "Rafael Oliveira",
     "Diogo Basaglia"
    ]
   },
   {
    "d": "女子健美",
    "t": [
     "Carmen Tocheniuk",
     "Tiana Flex",
     "Mariana Guayara Murcia"
    ]
   },
   {
    "d": "女子体格",
    "t": [
     "Naiana Nana",
     "Monique Menchao",
     "Fernanda Centaura"
    ]
   }
  ]
 },
 {
  "id": "maryland",
  "date": "2026-11-21",
  "name": "马里兰冠军之夜",
  "en": "Maryland Night of Champions Pro",
  "city": "陶森",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体、男子健体、形体、比基尼",
  "desc": "IFBB Pro League 职业赛（Maryland Night of Champions Pro），在美国陶森举办，设古典健体、男子健体、形体、比基尼组。含 40 岁以上大师组。各组冠军通常能拿到奥赛资格。",
  "dy": "Maryland Night of Champions Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-maryland-night-of-champions-pro/",
  "region": "world",
  "tz": -5,
  "lt": "10:00",
  "resNote": "官网只公布了 40 岁以上大师组成绩"
 },
 {
  "id": "mrbig-nat",
  "date": "2026-11-21",
  "name": "Mr Big 自然职业赛",
  "en": "Europe Naturals Pro Show",
  "city": "卡尔卡韦卢什",
  "country": "葡萄牙",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健美、古典健体、男子健体、形体、比基尼",
  "desc": "IFBB Pro League 自然职业赛（Mr Big Evolution Natural Pro），在葡萄牙举办，设男子健美、古典健体、男子健体、形体、比基尼组。自然职业赛，选手要通过药检。",
  "dy": "Mr Big Evolution Natural Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-mr-big-evolution-natural-pro-championships/",
  "region": "world",
  "tz": 0,
  "lt": "10:00",
  "res": [
   {
    "d": "男子健美",
    "t": [
     "Patrick Obinna Obijuru Jnr",
     "Fabrice Roland Ngabo"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Joshua Atease",
     "Paul-Emile Huet",
     "Samir Loqmane"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Maja Dahmke"
    ]
   },
   {
    "d": "健康身材",
    "t": [
     "Laura Forsyth",
     "Vanessa Tamba"
    ]
   }
  ]
 },
 {
  "id": "southern-nat",
  "date": "2026-11-21",
  "name": "南方自然对决职业赛",
  "en": "Southern Natural Showdown Pro",
  "city": "劳伦斯维尔",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体、男子健体",
  "desc": "IFBB Pro League 自然职业赛（Southern Natural Showdown Pro），在美国劳伦斯维尔举办，设古典健体、男子健体组。自然职业赛，选手要通过药检。",
  "dy": "Southern Natural Showdown Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-southern-natural-pro/",
  "region": "world",
  "tz": -5,
  "lt": "10:00",
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Yongseung Lee",
     "Farid Muhammad-Aceto",
     "Andrew Olugbile"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Marc Florens Louis",
     "Deonte Jackson",
     "Terrell Robertson"
    ]
   }
  ]
 },
 {
  "id": "thailand",
  "date": "2026-11-21",
  "name": "泰国职业赛",
  "en": "Thailand Pro",
  "city": "泰国",
  "country": "泰国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体",
  "desc": "IFBB Pro League 职业赛（Thailand Pro），在泰国举办，设古典健体组。离国内近，亚洲古典健体选手常去。各组冠军通常能拿到奥赛资格。",
  "dy": "Thailand Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-thailand-pro-2/",
  "region": "world",
  "tz": 7,
  "lt": "10:00",
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Mohammed Murshed",
     "Vahid Badpei",
     "Moh Diky Nur Yufa"
    ]
   }
  ]
 },
 {
  "id": "hawaii",
  "date": "2026-11-21",
  "name": "肖恩·雷夏威夷精英赛",
  "en": "Shawn Ray's Hawaiian Classic",
  "city": "檀香山",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健体、比基尼",
  "desc": "IFBB Pro League 职业赛（Shawn Ray's Hawaiian Classic），在美国檀香山举办，设男子健体、比基尼组。传奇健美选手肖恩·雷主办，含 40 岁以上大师组。各组冠军通常能拿到奥赛资格。",
  "dy": "Shawn Ray's Hawaiian Classic 健美",
  "url": "https://www.ifbbpro.com/competition/2026-shawn-rays-hawaiian-classic-masters-pro/",
  "region": "world",
  "tz": -10,
  "lt": "10:00",
  "resNote": "官网只公布了 40 岁以上大师组成绩"
 },
 {
  "id": "atlantic",
  "date": "2026-11-21",
  "end": "2026-11-22",
  "name": "大西洋海岸职业赛",
  "en": "Atlantic Coast Pro",
  "city": "劳德代尔堡",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健美、212 健美、古典健体、男子健体、形体、女子体格、比基尼",
  "desc": "IFBB Pro League 职业赛（Atlantic Coast Pro），在美国劳德代尔堡举办，设男子健美、212 健美、古典健体、男子健体、形体、女子体格、比基尼组。年底组别最全的美国职业赛之一。各组冠军通常能拿到奥赛资格。",
  "dy": "Atlantic Coast Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-atlantic-coast-pro/",
  "region": "world",
  "tz": -5,
  "lt": "10:00",
  "res": [
   {
    "d": "形体",
    "t": [
     "Manuella Lima",
     "Nicole Zenobia Graham",
     "Taylor Santucci"
    ]
   }
  ],
  "resNote": "其他组别官网还没整理完"
 },
 {
  "id": "mrbig-masters",
  "date": "2026-11-22",
  "name": "Mr Big 大师职业赛",
  "en": "Mr Big Evolution Masters Pro",
  "city": "葡萄牙",
  "country": "葡萄牙",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健美、212 健美、古典健体、男子健体、女子健美、形体、女子体格、比基尼",
  "desc": "IFBB Pro League 职业赛（Mr Big Evolution Masters Pro），在葡萄牙举办，设男子健美、212 健美、古典健体、男子健体、女子健美、形体、女子体格、比基尼组。40 岁以上大师组职业赛。各组冠军通常能拿到奥赛资格。",
  "dy": "Mr Big Evolution Masters Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-mr-big-evolution-pro-portugal-masters/",
  "region": "world",
  "tz": 0,
  "lt": "10:00",
  "resNote": "官网只公布了 40 岁以上大师组成绩"
 },
 {
  "id": "spain-opare",
  "date": "2026-11-20",
  "name": "西班牙大奖赛职业赛",
  "en": "Spanish Grand Prix Pro",
  "city": "马德里",
  "country": "西班牙",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体、男子健体、形体、比基尼",
  "desc": "IFBB Pro League 职业赛（Spanish Grand Prix Pro），在西班牙马德里举办，设古典健体、男子健体、形体、比基尼等组。各组冠军通常能拿到奥赛资格。",
  "dy": "Spain Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-spanish-grand-prix-pro/",
  "region": "world",
  "tz": 1,
  "lt": "10:00",
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Tomislav Strmecki",
     "Zhivko Petkov",
     "Danis Afari Rose"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Sidy Pouye",
     "Youssef Cherrate",
     "Omar Suleiman"
    ]
   },
   {
    "d": "形体",
    "t": [
     "Daniela Stephanie Montero Encarnacion",
     "Paulina Pontus",
     "Helen Zavitsanou"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Ivanna Escandar",
     "Luca Katai",
     "Rania Stamatiadou"
    ]
   }
  ],
  "end": "2026-11-22"
 },
 {
  "id": "spain-martinez",
  "date": "2026-11-29",
  "name": "西班牙职业赛（Martinez）",
  "en": "Spain Pro (Emilio Martinez)",
  "city": "西班牙",
  "country": "西班牙",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健美、比基尼",
  "desc": "IFBB Pro League 职业赛（Spain Pro (Emilio Martinez)），在西班牙举办，设男子健美、比基尼组。各组冠军通常能拿到奥赛资格。",
  "dy": "Spain Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-bigman-weekend-championships-pro-show/",
  "region": "world",
  "tz": 1,
  "lt": "10:00",
  "res": [
   {
    "d": "男子健美",
    "t": [
     "Blessing Awodibu",
     "Iain Valliere",
     "Pablo Llopis Munoz"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Ivanna Escandar",
     "Amelie Fronzaroli",
     "Chantal Hill"
    ]
   }
  ]
 },
 {
  "id": "taiwan",
  "date": "2026-12-04",
  "end": "2026-12-06",
  "name": "台湾职业赛",
  "en": "Taiwan Pro",
  "city": "台湾",
  "country": "中国台湾",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "212 健美、古典健体、男子健体、形体、比基尼、健康身材、Fit Model",
  "desc": "IFBB Pro League 职业赛（Taiwan Pro），在中国台湾举办，设212 健美、古典健体、男子健体、形体、比基尼、健康身材、Fit Model 组。各组冠军通常能拿到奥赛资格。",
  "dy": "Taiwan Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-taiwan-pro-grand-finale/",
  "region": "cn",
  "time": "10:00",
  "est": true,
  "res": [
   {
    "d": "212 健美",
    "t": [
     "Andrei Melnikov",
     "Seonghwan Kim",
     "Young Gyu Kim"
    ]
   },
   {
    "d": "古典健体",
    "t": [
     "Wen Hsin Huang",
     "Jun Lang Han",
     "Jimin Jung"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Farouq Ishimoto",
     "Muhammad Rifqi",
     "Chien Hsin Chen"
    ]
   },
   {
    "d": "形体",
    "t": [
     "Polina Polyanskaya",
     "Tereza Linhartova",
     "Semi Kim"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Christina Yue",
     "Da Hye Jeon",
     "A-Song Moon"
    ]
   },
   {
    "d": "健康身材",
    "t": [
     "Marice Barros Patrizzi",
     "Monika Kupis",
     "Rosemary Rodriguez"
    ]
   },
   {
    "d": "Fit Model",
    "t": [
     "Alicia Young",
     "Larissa Rosenberger",
     "Taylor Olivia Carney-Martin"
    ]
   }
  ]
 },
 {
  "id": "bay",
  "date": "2026-12-05",
  "name": "海湾之战职业赛",
  "en": "Battle on the Bay Pro",
  "city": "联合城",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "比基尼",
  "desc": "IFBB Pro League 职业赛（Battle on the Bay Pro），在美国联合城举办，设比基尼组。各组冠军通常能拿到奥赛资格。",
  "dy": "Battle on the Bay Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world",
  "tz": -8,
  "lt": "10:00",
  "res": [
   {
    "d": "比基尼",
    "t": [
     "Iulia Baba",
     "Chunyan Wilburn",
     "Cindy Lam"
    ]
   }
  ]
 },
 {
  "id": "saudi",
  "date": "2026-12-05",
  "end": "2026-12-06",
  "name": "沙特职业赛",
  "en": "Saudi Arabia Pro",
  "city": "利雅得",
  "country": "沙特阿拉伯",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "212 健美、古典健体、男子健体",
  "desc": "IFBB Pro League 职业赛（Saudi Arabia Pro），在沙特阿拉伯利雅得举办，设212 健美、古典健体、男子健体组。中东奖金很高的职业赛。各组冠军通常能拿到奥赛资格。",
  "dy": "Saudi Arabia Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world",
  "tz": 3,
  "lt": "10:00",
  "res": [
   {
    "d": "212 健美",
    "t": [
     "Mohamed Gomaa",
     "Abdel Hameed Shabaan",
     "Rajakumaran Mathavan"
    ]
   },
   {
    "d": "古典健体",
    "t": [
     "Mohammed Murshed",
     "Ahmed Alkhalifah",
     "Mohamed Gouda"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Michael Van Niekerk",
     "Hashem Alfotewi",
     "Maged Mansour"
    ]
   }
  ]
 },
 {
  "id": "sa",
  "date": "2026-12-05",
  "end": "2026-12-06",
  "name": "南非职业赛",
  "en": "South Africa Pro",
  "city": "南非",
  "country": "南非",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "轮椅健美、比基尼",
  "desc": "IFBB Pro League 职业赛（South Africa Pro），在南非举办，设轮椅健美、比基尼组。各组冠军通常能拿到奥赛资格。",
  "dy": "South Africa Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-african-pro/",
  "region": "world",
  "tz": 2,
  "lt": "10:00",
  "res": [
   {
    "d": "轮椅健美",
    "t": [
     "Cosmo Trikes"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Luca Katai",
     "Alisa Nemtinova",
     "Sharon Pezzera"
    ]
   }
  ]
 },
 {
  "id": "nacional",
  "date": "2026-12-05",
  "name": "巴西 Nacional 职业赛",
  "en": "MuscleContest Nacional Pro",
  "city": "坎皮纳斯",
  "country": "巴西",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "健康身材",
  "desc": "IFBB Pro League 职业赛（MuscleContest Nacional Pro），在巴西坎皮纳斯举办，只设女子健康身材（Wellness）组。巴西是 Wellness 组别的发源地。冠军通常能拿到奥赛资格。",
  "dy": "MuscleContest Nacional Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world",
  "tz": -3,
  "lt": "10:00",
  "res": [
   {
    "d": "健康身材",
    "t": [
     "Beatriz Catussatto",
     "Brenda Moura",
     "Aline Aline Souza"
    ]
   }
  ]
 },
 {
  "id": "austria",
  "date": "2026-12-12",
  "name": "奥地利职业赛",
  "en": "Austria Pro",
  "city": "施韦夏特",
  "country": "奥地利",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体",
  "desc": "IFBB Pro League 职业赛（Austria Pro），在奥地利施韦夏特举办，设古典健体组。40 岁以上大师组。各组冠军通常能拿到奥赛资格。",
  "dy": "Austria Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-musclecontest-austria-pro/",
  "region": "world",
  "tz": 1,
  "lt": "10:00",
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Tomislav Strmecki",
     "Zhivko Petkov",
     "Carlo Michellini"
    ]
   }
  ]
 },
 {
  "id": "argentina",
  "date": "2026-12-13",
  "name": "阿根廷职业赛",
  "en": "Argentina Pro",
  "city": "阿根廷",
  "country": "阿根廷",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健体、比基尼",
  "desc": "IFBB Pro League 职业赛（Argentina Pro），在阿根廷举办，设男子健体、比基尼组。各组冠军通常能拿到奥赛资格。",
  "dy": "Argentina Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-argentina-sur-pro-cup/",
  "region": "world",
  "tz": -3,
  "lt": "10:00",
  "res": [
   {
    "d": "男子健体",
    "t": [
     "Vitor Chaves",
     "Francisco Martinez",
     "Rafael Oliveira"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Amanda Campos",
     "Beatriz Maiara Rocha Da Silva",
     "Carolina Coria"
    ]
   }
  ]
 },
 {
  "id": "india",
  "date": "2026-12-18",
  "end": "2026-12-20",
  "name": "印度职业赛",
  "en": "India Pro",
  "city": "孟买",
  "country": "印度",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体、男子健体、比基尼",
  "desc": "IFBB Pro League 职业赛（India Pro），在印度孟买举办，设古典健体、男子健体、比基尼组。年底最后几场职业赛之一。各组冠军通常能拿到奥赛资格。",
  "dy": "India Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-india-pro/",
  "region": "world",
  "tz": 5.5,
  "lt": "10:00",
  "res": [
   {
    "d": "古典健体",
    "t": [
     "Vahid Badpei",
     "Dylan Dawson",
     "Mohammad Salar Ravanshad"
    ]
   },
   {
    "d": "男子健体",
    "t": [
     "Anik Ghosh",
     "Vardhan Malhotra",
     "Manoj Patil"
    ]
   },
   {
    "d": "比基尼",
    "t": [
     "Rania Stamatiadou",
     "Verushqa Andrade",
     "Alisa Nemtinova"
    ]
   }
  ]
 },
 {
  "id": "bharat",
  "date": "2026-12-18",
  "end": "2026-12-20",
  "name": "巴拉特印度职业赛",
  "en": "Bharat India Pro",
  "city": "孟买",
  "country": "印度",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "轮椅健美",
  "desc": "IFBB Pro League 职业赛（Bharat India Pro），在印度孟买举办，设轮椅健美组。轮椅健美职业赛。各组冠军通常能拿到奥赛资格。",
  "dy": "Bharat India Pro 健美",
  "url": "https://www.ifbbpro.com/competition/2026-india-pro/",
  "region": "world",
  "tz": 5.5,
  "lt": "10:00",
  "res": [
   {
    "d": "轮椅健美",
    "t": [
     "Manpreet Singh",
     "Ravinder Singh"
    ]
   }
  ]
 },
 {
  "id": "arnold-27",
  "name": "2027 阿诺德传奇赛",
  "en": "Arnold Classic",
  "city": "哥伦布",
  "country": "美国",
  "org": "阿诺德",
  "level": "IFBB 顶级职业赛",
  "divs": "全部职业组别",
  "desc": "健美界仅次于奥赛的大赛，由阿诺·施瓦辛格创办，每年在美国哥伦布举办，冠军奖金和名气都很高。2027 年定在 3 月 4 日到 7 日。",
  "dy": "阿诺德传奇赛 Arnold Classic",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world",
  "date": "2027-03-04",
  "end": "2027-03-07"
 },
 {
  "id": "olympia-27",
  "name": "2027 奥林匹亚（奥赛）",
  "city": "拉斯维加斯",
  "org": "奥赛",
  "level": "世界最高水平",
  "divs": "全部职业组别",
  "desc": "世界最高水平的健美比赛，每年在美国拉斯维加斯举办。各组别的冠军就是当年的世界冠军（比如 Mr. Olympia）。2027 年日期官方还没公布。",
  "dy": "奥赛 Olympia",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "japan-27",
  "date": "2027-02-27",
  "name": "日本职业赛",
  "en": "Musclecontest Japan Pro",
  "city": "东京",
  "country": "日本",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健体",
  "desc": "IFBB Pro League 职业赛（Musclecontest Japan Pro），在日本东京举办。目前核对到的组别有男子健体，其他组别以官网赛程为准。",
  "dy": "Musclecontest Japan Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "fitworld-27",
  "date": "2027-03-06",
  "name": "Fitworld 职业赛",
  "en": "Fitworld Pro",
  "city": "圣地亚哥",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体",
  "desc": "IFBB Pro League 职业赛（Fitworld Pro），在美国圣地亚哥举办。目前核对到的组别有古典健体，其他组别以官网赛程为准。",
  "dy": "Fitworld Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "arnold-uk-27",
  "date": "2027-03-19",
  "end": "2027-03-21",
  "name": "阿诺德英国站",
  "en": "Arnold Classic UK",
  "city": "伯明翰",
  "country": "英国",
  "org": "阿诺德",
  "level": "IFBB 职业赛",
  "divs": "男子健美、古典健体、男子健体",
  "desc": "IFBB Pro League 职业赛（Arnold Classic UK），在英国伯明翰举办。目前核对到的组别有男子健美、古典健体、男子健体，其他组别以官网赛程为准。",
  "dy": "Arnold Classic UK 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "utah-27",
  "date": "2027-03-20",
  "name": "犹他杯职业赛",
  "en": "Utah Cup Pro",
  "city": "盐湖城",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体",
  "desc": "IFBB Pro League 职业赛（Utah Cup Pro），在美国盐湖城举办。目前核对到的组别有古典健体，其他组别以官网赛程为准。",
  "dy": "Utah Cup Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "taiwan-27",
  "date": "2027-03-28",
  "name": "台湾职业赛",
  "en": "Taiwan Pro",
  "city": "高雄",
  "country": "中国台湾",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健体",
  "desc": "IFBB Pro League 职业赛（Taiwan Pro），在中国台湾高雄举办。目前核对到的组别有男子健体，其他组别以官网赛程为准。",
  "dy": "Taiwan Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "benelux-27",
  "date": "2027-03-28",
  "name": "比荷卢职业赛",
  "en": "Benelux Pro",
  "city": "奥斯",
  "country": "荷兰",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体",
  "desc": "IFBB Pro League 职业赛（Benelux Pro），在荷兰奥斯举办。目前核对到的组别有古典健体，其他组别以官网赛程为准。",
  "dy": "Benelux Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "tricity-27",
  "date": "2027-04-03",
  "name": "Tri-City 职业赛",
  "en": "Tri-City Pro",
  "city": "哥伦布（佐治亚州）",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "古典健体、男子健体",
  "desc": "IFBB Pro League 职业赛（Tri-City Pro），在美国哥伦布（佐治亚州）举办。目前核对到的组别有古典健体、男子健体，其他组别以官网赛程为准。",
  "dy": "Tri-City Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "fibo-27",
  "date": "2027-04-10",
  "name": "FIBO 职业赛",
  "en": "FIBO Pro",
  "city": "科隆",
  "country": "德国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健美、古典健体",
  "desc": "IFBB Pro League 职业赛（FIBO Pro），在德国科隆举办。目前核对到的组别有男子健美、古典健体，其他组别以官网赛程为准。",
  "dy": "FIBO Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "wasatch-27",
  "date": "2027-04-17",
  "name": "Wasatch Warrior 职业赛",
  "en": "Wasatch Warrior Pro",
  "city": "桑迪",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健体",
  "desc": "IFBB Pro League 职业赛（Wasatch Warrior Pro），在美国桑迪举办。目前核对到的组别有男子健体，其他组别以官网赛程为准。",
  "dy": "Wasatch Warrior Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "la-27",
  "date": "2027-04-17",
  "name": "洛杉矶大奖赛职业赛",
  "en": "Los Angeles Grand Prix Pro",
  "city": "阿纳海姆",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健体",
  "desc": "IFBB Pro League 职业赛（Los Angeles Grand Prix Pro），在美国阿纳海姆举办。目前核对到的组别有男子健体，其他组别以官网赛程为准。",
  "dy": "Los Angeles Grand Prix Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "nordeste-27",
  "date": "2027-04-17",
  "name": "巴西 Nordeste 职业赛",
  "en": "Musclecontest Nordeste Pro",
  "city": "累西腓",
  "country": "巴西",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健体",
  "desc": "IFBB Pro League 职业赛（Musclecontest Nordeste Pro），在巴西累西腓举办。目前核对到的组别有男子健体，其他组别以官网赛程为准。",
  "dy": "Musclecontest Nordeste Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "dallas-27",
  "date": "2027-04-17",
  "name": "达拉斯职业赛",
  "en": "Dallas Pro",
  "city": "达拉斯",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健美、212 健美",
  "desc": "IFBB Pro League 职业赛（Dallas Pro），在美国达拉斯举办。目前核对到的组别有男子健美、212 健美，其他组别以官网赛程为准。",
  "dy": "Dallas Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "emerald-nat-27",
  "date": "2027-04-23",
  "name": "翡翠杯自然职业赛",
  "en": "Emerald Cup Natural Pro",
  "city": "贝尔维尤",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健美、古典健体、男子健体",
  "desc": "IFBB Pro League 职业赛（Emerald Cup Natural Pro），在美国贝尔维尤举办。目前核对到的组别有男子健美、古典健体、男子健体，其他组别以官网赛程为准。",
  "dy": "Emerald Cup Natural Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "arnold-br-27",
  "date": "2027-04-23",
  "end": "2027-04-25",
  "name": "阿诺德巴西站",
  "en": "Arnold Classic Brazil",
  "city": "圣保罗",
  "country": "巴西",
  "org": "阿诺德",
  "level": "IFBB 职业赛",
  "divs": "男子健美、古典健体",
  "desc": "IFBB Pro League 职业赛（Arnold Classic Brazil），在巴西圣保罗举办。目前核对到的组别有男子健美、古典健体，其他组别以官网赛程为准。",
  "dy": "Arnold Classic Brazil 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "ny-27",
  "date": "2027-04-30",
  "end": "2027-05-01",
  "name": "纽约职业赛",
  "en": "New York Pro",
  "city": "蒂内克",
  "country": "美国",
  "org": "IFBB",
  "level": "IFBB 职业赛",
  "divs": "男子健美、212 健美、古典健体、男子健体",
  "desc": "IFBB Pro League 职业赛（New York Pro），在美国蒂内克举办。目前核对到的组别有男子健美、212 健美、古典健体、男子健体，其他组别以官网赛程为准。",
  "dy": "New York Pro 健美",
  "url": "https://www.ifbbpro.com/schedule/",
  "region": "world"
 },
 {
  "id": "mg-6b276cfe77c65eb335782084",
  "date": "2027-04-17",
  "name": "2027寰际星耀资格赛（上海站）",
  "city": "上海",
  "org": "寰际",
  "level": "商业赛",
  "divs": "男子传统健美、男子古典健体、男子健体、女子比基尼、女子Fit Model、女子形体 等 7 个项目",
  "desc": "地点：上海市。项目：男子传统健美、男子古典健体、男子健体、女子比基尼、女子Fit Model、女子形体 等 7 个项目。组别：公开组、青年组、新秀组、在校组、大师组。组别丰富、发卡赛资格、高规格舞台、有新秀大学生组别。报名在微信小程序“健美赛事报名”，以官方页面为准。",
  "dy": "寰际星耀资格赛（上海站）",
  "url": "https://open.musclegame.cn/events/6b276cfe77c65eb335782084",
  "region": "cn",
  "time": "09:00",
  "est": true,
  "src": "musclegame"
 },
 {
  "id": "mg-6b276ff477c65eb335783591",
  "date": "2027-04-17",
  "name": "2027寰际自然资格赛（上海站）",
  "city": "上海",
  "org": "寰际",
  "level": "商业赛",
  "divs": "男子传统健美、男子古典健体、男子健体、女子比基尼、女子Fit Model、女子形体 等 7 个项目",
  "desc": "地点：上海市。项目：男子传统健美、男子古典健体、男子健体、女子比基尼、女子Fit Model、女子形体 等 7 个项目。组别：公开组、青年组、新秀组、在校组、大师组。IFBB全球权威赛事、亚洲顶级舞美、中国权威赛事、可获取自然拿卡赛资格。报名费 499元/人。报名在微信小程序“健美赛事报名”，以官方页面为准。",
  "dy": "寰际自然资格赛（上海站）",
  "url": "https://open.musclegame.cn/events/6b276ff477c65eb335783591",
  "region": "cn",
  "time": "09:00",
  "est": true,
  "src": "musclegame"
 },
 {
  "id": "mg-6b27747c77c65eb3357857dc",
  "date": "2027-04-18",
  "name": "2027寰际中国公开职业赛（上海站）",
  "city": "上海",
  "org": "寰际",
  "level": "职业赛",
  "divs": "男子古典健体、男子健体、女子比基尼",
  "desc": "地点：上海市。项目：男子古典健体、男子健体、女子比基尼。组别：职业组。IFBB全球权威赛事、亚洲顶级舞美、中国权威赛事、职业赛。报名费 请咨询寰际客服。报名在微信小程序“健美赛事报名”，以官方页面为准。",
  "dy": "寰际中国公开职业赛（上海站）",
  "url": "https://open.musclegame.cn/events/6b27747c77c65eb3357857dc",
  "region": "cn",
  "time": "09:00",
  "est": true,
  "src": "musclegame"
 },
 {
  "id": "mg-6b235b4a67bda46632b6964c",
  "date": "2027-09-11",
  "name": "寰际亚洲自然锦标赛",
  "city": "三亚",
  "org": "寰际",
  "level": "自然锦标赛",
  "divs": "自然健美各组",
  "desc": "2027 寰际亚洲自然锦标赛，在海南三亚举办，赛事页写明有 14 张自然职业卡。",
  "dy": "寰际亚洲自然锦标赛 三亚",
  "url": "https://open.musclegame.cn/events/6b235b4a67bda46632b6964c"
 }
]
"""#
