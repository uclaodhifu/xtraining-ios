import SwiftUI

// MARK: 动作库：要领是自己写的，肌肉图用 App 自己画的人体图（不用来源不明的图片）
struct LibEx: Identifiable, Hashable, Decodable {
    var id: String { name }
    let name: String
    let enName: String
    let part: String
    let assist: [String]     // 辅助发力的部位
    let equip: String
    let enEquip: String
    let steps: [String]
    let enSteps: [String]
    let tips: [String]
    let enTips: [String]
    var aliases: [String] = []

    var displayName: String { AppLang.isChinese ? name : enName }
    var displayEquip: String { AppLang.isChinese ? equip : enEquip }
    var displaySteps: [String] { AppLang.isChinese ? steps : enSteps }
    var displayTips: [String] { AppLang.isChinese ? tips : enTips }
}

enum ExerciseLib {
    /// 内置动作 + 3D 素材带来的新动作（ex3d.json）。原来 40 个的名字和要领不变，只补上别名
    static let all: [LibEx] = {
        let extra = ExerciseArtLib.library
        let alias = Dictionary(extra.map { ($0.name, $0.aliases) }, uniquingKeysWith: { a, _ in a })
        let own = Set(builtIn.map(\.name))
        return builtIn.map { var x = $0; x.aliases = alias[x.name] ?? []; return x }
            + extra.filter { !own.contains($0.name) && !$0.steps.isEmpty }
    }()

    /// 名字、英文名、别名 → 动作。名字优先，别名不会盖住别的动作的正名
    private static let index: [String: LibEx] = {
        var m: [String: LibEx] = [:]
        for x in all { for k in [x.name, x.enName] where m[k.lowercased()] == nil { m[k.lowercased()] = x } }
        for x in all { for k in x.aliases where m[k.lowercased()] == nil { m[k.lowercased()] = x } }
        return m
    }()

    /// 新动作的英文名（英文界面显示用）
    static let englishByName: [String: String] = Dictionary(all.map { ($0.name, $0.enName) }, uniquingKeysWith: { a, _ in a })

    /// 精确找：自己建的动作 → 正名 → 常用英文简写 → 别名。不做「包含」匹配，动作多了会认错
    static func find(_ name: String) -> LibEx? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        if let mine = CustomExerciseStore.find(key) { return mine.libEx }
        return official(key)
    }

    /// 只在动作库里找，不看自己建的
    static func official(_ name: String) -> LibEx? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        if let zh = DataVocab.englishToChineseExercise[key], let hit = index[zh.lowercased()] { return hit }
        return index[key]
    }

    /// 搜索：名字、英文名、别名、器械，都是包含就算
    static func matches(_ x: LibEx, _ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        return ([x.name, x.enName, x.displayEquip] + x.aliases).contains { $0.localizedCaseInsensitiveContains(q) }
    }

    static let builtIn: [LibEx] = [
        // 胸 Chest
        LibEx(
            name: "卧推", enName: "Bench Press", part: "胸", assist: ["肩", "手臂"],
            equip: "杠铃 · 平凳", enEquip: "Barbell · Flat Bench",
            steps: ["躺平，眼睛在杠下方，双脚踩实地面", "握距比肩宽一拳，肩胛骨往后下收紧，胸挺起", "吸气，杠慢慢落到乳头下沿，小臂保持垂直", "脚蹬地，呼气把杠推回起点"],
            enSteps: ["Lie flat with eyes under the bar and feet planted firmly on the floor.", "Grip slightly wider than shoulders, retract and depress shoulder blades, and lift your chest.", "Inhale and lower the bar under control to your lower chest while keeping forearms vertical.", "Drive through your feet and exhale as you press the bar back up."],
            tips: ["手肘和身体大约 45°，别完全打开", "臀部不要离开凳子"],
            enTips: ["Keep elbows tucked at roughly 45° rather than flared straight out.", "Keep your glutes on the bench throughout the press."]
        ),
        LibEx(
            name: "上斜卧推", enName: "Incline Bench Press", part: "胸", assist: ["肩", "手臂"],
            equip: "杠铃/哑铃 · 上斜凳 30°", enEquip: "Barbell / Dumbbells · 30° Incline Bench",
            steps: ["凳子调到 30° 左右", "肩胛收紧，杠落在锁骨下方", "向上推到手臂接近伸直"],
            enSteps: ["Set the bench to about a 30° incline.", "Retract your shoulder blades and lower the weight just below your collarbone.", "Press upward until your arms are nearly locked out."],
            tips: ["角度太高会变成练肩", "下放控制 2 秒"],
            enTips: ["A steeper angle shifts the load onto your front delts.", "Control the lowering phase for about 2 seconds."]
        ),
        LibEx(
            name: "哑铃卧推", enName: "Dumbbell Bench Press", part: "胸", assist: ["肩", "手臂"],
            equip: "哑铃 · 平凳", enEquip: "Dumbbells · Flat Bench",
            steps: ["哑铃放大腿上，躺下时顺势送到胸前", "掌心朝前，下放到胸两侧有拉伸感", "向上推并稍微向内合拢"],
            enSteps: ["Rest the dumbbells on your thighs and kick them up as you lie back.", "Lower the weights beside your chest until you feel a deep stretch.", "Press upward and slightly inward without banging the dumbbells together."],
            tips: ["比杠铃行程更大，重量先轻一点"],
            enTips: ["Range of motion is greater than a barbell—start with a lighter weight."]
        ),
        LibEx(
            name: "蝴蝶机夹胸", enName: "Pec Deck Fly", part: "胸", assist: ["肩"],
            equip: "蝴蝶机", enEquip: "Pec Deck Machine",
            steps: ["座椅调到把手与胸同高", "手肘微屈固定，像抱大树一样向内合拢", "顶峰停 1 秒，慢慢打开"],
            enSteps: ["Adjust the seat so the handles align with mid-chest.", "Keep a slight fixed bend in your elbows and bring the handles together in an arc.", "Squeeze for 1 second at the center, then open back under control."],
            tips: ["打开时别超过身体平面太多，保护肩"],
            enTips: ["Don't let your arms drift too far behind your torso to protect your shoulders."]
        ),
        LibEx(
            name: "双杠臂屈伸", enName: "Chest Dip", part: "胸", assist: ["手臂", "肩"],
            equip: "双杠", enEquip: "Dip Bars",
            steps: ["撑起身体，手臂伸直", "身体略前倾，屈肘下放到大臂与地面平行", "推回起点"],
            enSteps: ["Support yourself on the parallel bars with arms extended.", "Lean your torso slightly forward and lower until your upper arms are parallel to the floor.", "Press back up to the starting position."],
            tips: ["身体越前倾越练胸，越直越练三头", "肩不舒服就别放太深"],
            enTips: ["More forward lean targets chest; staying upright emphasizes triceps.", "Stop short of any front-shoulder discomfort."]
        ),
        LibEx(
            name: "绳索夹胸", enName: "Cable Crossover", part: "胸", assist: ["肩"],
            equip: "龙门架", enEquip: "Cable Machine",
            steps: ["滑轮调到高位，一手一个把手，向前一步", "手肘微屈，向前下方合拢到腹前", "慢慢回到胸部打开"],
            enSteps: ["Set both pulleys high, grab a handle in each hand, and step forward.", "With a slight bend in your elbows, sweep your hands forward and down to meet in front of your torso.", "Return slowly until your chest is stretched open."],
            tips: ["上身稳定，别靠身体前后晃"],
            enTips: ["Keep your torso steady instead of swinging with momentum."]
        ),
        LibEx(
            name: "俯卧撑", enName: "Push-Up", part: "胸", assist: ["手臂", "肩"],
            equip: "徒手", enEquip: "Bodyweight",
            steps: ["双手略宽于肩，身体从头到脚一条直线", "屈肘下放到胸接近地面", "推回起点"],
            enSteps: ["Place hands slightly wider than shoulder-width with a straight line from head to heels.", "Lower under control until your chest nearly touches the floor.", "Press back up to full extension."],
            tips: ["收紧腹部和臀部，别塌腰"],
            enTips: ["Brace your core and glutes so your hips don't sag."]
        ),

        // 肩 Shoulders
        LibEx(
            name: "推举", enName: "Overhead Press", part: "肩", assist: ["手臂"],
            equip: "杠铃", enEquip: "Barbell",
            steps: ["站立，杠放在锁骨前，握距略宽于肩", "收紧腹部和臀部", "把杠垂直推过头顶，头从两臂间穿出", "控制着放回锁骨"],
            enSteps: ["Stand with the bar resting across your upper chest, grip just outside shoulder-width.", "Brace your abs and squeeze your glutes tightly.", "Press the bar straight overhead, pushing your head slightly through at the top.", "Lower back to your collarbone under control."],
            tips: ["别后仰借力"],
            enTips: ["Avoid leaning back excessively to turn it into an incline press."]
        ),
        LibEx(
            name: "哑铃推举", enName: "Dumbbell Shoulder Press", part: "肩", assist: ["手臂"],
            equip: "哑铃 · 凳子", enEquip: "Dumbbells · Bench",
            steps: ["坐直，哑铃举到耳朵两侧", "向上推到手臂接近伸直", "慢慢放回耳侧"],
            enSteps: ["Sit upright on a bench and hold the dumbbells at ear level.", "Press upward until your arms are nearly straight overhead.", "Lower slowly back to ear level."],
            tips: ["背靠稳，腰不要过度反弓"],
            enTips: ["Keep your back braced against the pad without arching your lower back."]
        ),
        LibEx(
            name: "侧平举", enName: "Lateral Raise", part: "肩", assist: [],
            equip: "哑铃", enEquip: "Dumbbells",
            steps: ["站立，哑铃垂在身体两侧，手肘微屈", "向两侧抬起到与肩同高", "顶峰停一下，慢慢放下"],
            enSteps: ["Stand with dumbbells at your sides and a soft bend in your elbows.", "Raise your arms out to the sides until parallel with your shoulders.", "Pause briefly at the top, then lower slowly."],
            tips: ["想象用手肘带动，不是用手", "重量轻一点，别耸肩"],
            enTips: ["Lead with your elbows rather than your hands.", "Use a lighter weight and keep your traps relaxed."]
        ),
        LibEx(
            name: "面拉", enName: "Face Pull", part: "肩", assist: ["背"],
            equip: "绳索", enEquip: "Cable Rope",
            steps: ["滑轮调到脸的高度，双手反握绳子", "向脸部拉，手肘高于手腕，向两边分开", "顶峰时肩胛收紧，再慢慢回放"],
            enSteps: ["Set a rope attachment at face height and grip it with thumbs pointing back.", "Pull the rope toward your face while flaring elbows high and separating your hands.", "Squeeze your rear delts and upper back at the peak, then return slowly."],
            tips: ["练后束和肩袖，对肩健康很好"],
            enTips: ["Great for rear delts and rotator cuff health—focus on control over heavy load."]
        ),
        LibEx(
            name: "反向飞鸟", enName: "Reverse Fly", part: "肩", assist: ["背"],
            equip: "哑铃/蝴蝶机", enEquip: "Dumbbells / Reverse Pec Deck",
            steps: ["俯身或坐在蝴蝶机上面朝机器", "手肘微屈，向两侧打开到与身体平齐", "慢慢回到起点"],
            enSteps: ["Hinge forward with dumbbells or sit facing a reverse pec deck machine.", "With elbows slightly bent, sweep your arms out to the sides in line with your shoulders.", "Control the return back to the start."],
            tips: ["别用背去夹，感受肩后侧"],
            enTips: ["Push outward rather than pinching your shoulder blades to keep tension on rear delts."]
        ),
        LibEx(
            name: "前平举", enName: "Front Raise", part: "肩", assist: [],
            equip: "哑铃/杠铃片", enEquip: "Dumbbells / Weight Plate",
            steps: ["站立，重量放在大腿前", "手臂微屈向前抬到与肩同高", "慢慢放下"],
            enSteps: ["Stand holding dumbbells or a plate in front of your thighs.", "With a slight elbow bend, raise the weight straight forward to shoulder height.", "Lower slowly without swinging."],
            tips: ["推类动作多的话，这个可以少练"],
            enTips: ["If you already do plenty of pressing, keep volume light on front raises."]
        ),

        // 背 Back
        LibEx(
            name: "引体向上", enName: "Pull-Up", part: "背", assist: ["手臂"],
            equip: "单杠", enEquip: "Pull-Up Bar",
            steps: ["握距比肩宽，悬挂时肩胛先往下沉", "用背把身体拉起，下巴过杠", "控制着下放到手臂伸直"],
            enSteps: ["Grip slightly wider than shoulder-width and depress your shoulder blades from a dead hang.", "Pull your chest toward the bar until your chin clears it.", "Lower smoothly back to a full stretch."],
            tips: ["拉不起来先用助力带或助力器械", "别荡身体"],
            enTips: ["Use an assisted machine or resistance band if needed to keep clean reps.", "Avoid kipping or swinging your legs."]
        ),
        LibEx(
            name: "高位下拉", enName: "Lat Pulldown", part: "背", assist: ["手臂"],
            equip: "下拉器械", enEquip: "Lat Pulldown Machine",
            steps: ["坐好压住大腿，握距比肩宽", "胸挺起，把杆拉到锁骨附近", "慢慢放回，感受背部拉长"],
            enSteps: ["Lock your thighs under the pad and grip the bar slightly wider than shoulders.", "Lift your chest and pull the bar down to your upper chest.", "Extend your arms back up slowly to get a full lat stretch."],
            tips: ["手只是钩子，用手肘往下往后带"],
            enTips: ["Think of your hands as hooks and drive your elbows down toward your hips."]
        ),
        LibEx(
            name: "杠铃划船", enName: "Barbell Row", part: "背", assist: ["手臂"],
            equip: "杠铃", enEquip: "Barbell",
            steps: ["俯身约 45°，背挺直，膝盖微屈", "把杠拉向肚脐方向", "顶峰挤压背部，再慢慢放下"],
            enSteps: ["Hinge forward about 45° with a flat back and soft knees.", "Row the barbell toward your lower ribs or navel.", "Squeeze your back at the top, then lower under control."],
            tips: ["腰要保持中立，别弓背"],
            enTips: ["Keep your spine neutral and avoid rounding your lower back."]
        ),
        LibEx(
            name: "坐姿划船", enName: "Seated Cable Row", part: "背", assist: ["手臂"],
            equip: "划船器械", enEquip: "Seated Cable Row",
            steps: ["坐直，双脚踩稳，抓住把手", "把把手拉向腹部，肩胛向后夹", "慢慢伸直手臂回去"],
            enSteps: ["Sit tall with feet braced on the footplates and grab the handle.", "Pull the handle toward your midsection while squeezing your shoulder blades together.", "Extend your arms back slowly for a controlled stretch."],
            tips: ["上身别前后摇"],
            enTips: ["Keep your torso steady instead of rocking back and forth."]
        ),
        LibEx(
            name: "硬拉", enName: "Deadlift", part: "背", assist: ["腿"],
            equip: "杠铃", enEquip: "Barbell",
            steps: ["双脚与髋同宽，杠贴着小腿", "屈髋屈膝抓杠，背挺直，胸挺起", "脚蹬地，杠贴着腿往上拉到站直", "屈髋把杠沿着腿放回地面"],
            enSteps: ["Stand hip-width with the bar over mid-foot and close to your shins.", "Hinge and bend knees to grip the bar, brace your core, and flatten your back.", "Push the floor away and keep the bar close to your legs until standing tall.", "Hinge at the hips to lower the bar back down along your legs."],
            tips: ["全程背部中立，宁可轻一点", "不要在顶端后仰"],
            enTips: ["Maintain a neutral spine throughout—drop the weight if your back rounds.", "Lock out by squeezing your glutes, not leaning backward."]
        ),
        LibEx(
            name: "单臂哑铃划船", enName: "Single-Arm Dumbbell Row", part: "背", assist: ["手臂"],
            equip: "哑铃 · 平凳", enEquip: "Dumbbell · Flat Bench",
            steps: ["一手一膝撑在凳上，背平", "另一只手把哑铃拉向髋部", "慢慢放下到手臂伸直"],
            enSteps: ["Brace one hand and knee on a bench with a flat back.", "Row the dumbbell back toward your hip in a slight arc.", "Lower slowly until your arm and lat are fully stretched."],
            tips: ["往髋的方向拉，比往胸拉更练背阔"],
            enTips: ["Pulling toward your hip targets the lats much better than pulling straight up to your chest."]
        ),
        LibEx(
            name: "单臂下拉", enName: "Single-Arm Lat Pulldown", part: "背", assist: ["手臂"],
            equip: "绳索", enEquip: "Cable Machine",
            steps: ["单手握把手，身体侧对或面对器械", "手肘往下往身体侧边拉", "慢慢放回，背部充分拉伸"],
            enSteps: ["Grip a single handle with one hand, seated or kneeling facing the stack.", "Drive your elbow down and tight toward your side.", "Control the handle back up for a deep lat stretch."],
            tips: ["适合找背阔发力的感觉"],
            enTips: ["Ideal for building a strong mind-muscle connection with each lat independently."]
        ),
        LibEx(
            name: "T杠划船", enName: "T-Bar Row", part: "背", assist: ["手臂"],
            equip: "T 杠", enEquip: "T-Bar / Landmine",
            steps: ["跨在杠两侧，俯身背挺直", "把杠拉向胸腹之间", "慢慢放下"],
            enSteps: ["Straddle the bar, hinge at the hips, and keep your back flat.", "Pull the handle toward your lower chest or upper abs.", "Lower slowly under control."],
            tips: ["窄握偏中背，宽握偏上背"],
            enTips: ["A narrow neutral grip hits mid-back and lats; a wider grip emphasizes upper back."]
        ),

        // 腿 Legs
        LibEx(
            name: "深蹲", enName: "Squat", part: "腿", assist: ["背"],
            equip: "杠铃 · 深蹲架", enEquip: "Barbell · Squat Rack",
            steps: ["杠放在斜方肌上，双脚略宽于肩，脚尖微向外", "吸气收紧腹部，屈髋屈膝往下坐", "蹲到大腿至少与地面平行", "脚掌发力站起来"],
            enSteps: ["Rest the bar across your upper back, stand slightly wider than shoulder-width with toes turned slightly out.", "Inhale, brace your core, and sit down by breaking at hips and knees together.", "Descend until your thighs are at least parallel to the floor.", "Drive evenly through your feet to stand back up."],
            tips: ["膝盖跟脚尖同一方向", "全程脚跟不离地"],
            enTips: ["Track your knees in line with your toes.", "Keep your whole foot—especially your heels—planted flat."]
        ),
        LibEx(
            name: "腿举", enName: "Leg Press", part: "腿", assist: [],
            equip: "腿举机", enEquip: "Leg Press Machine",
            steps: ["背和臀贴紧靠垫，脚放在踏板中间", "放下到膝盖接近 90°", "蹬回去，膝盖别锁死"],
            enSteps: ["Press your back and glutes firmly into the pad with feet centered on the sled.", "Lower the sled until your knees reach roughly 90° (or as deep as your lower back stays flat).", "Press back up without hyperextending your knees."],
            tips: ["脚放高偏臀腿后侧，放低偏股四头"],
            enTips: ["Higher foot placement targets glutes and hamstrings; lower placement emphasizes quads."]
        ),
        LibEx(
            name: "罗马尼亚硬拉", enName: "Romanian Deadlift", part: "腿", assist: ["背"],
            equip: "杠铃/哑铃", enEquip: "Barbell / Dumbbells",
            steps: ["站立持杠，膝盖微屈", "屈髋把臀往后送，杠沿着腿下滑", "大腿后侧有明显拉伸时，夹臀站起"],
            enSteps: ["Stand holding the weight with a slight, soft bend in your knees.", "Push your hips straight back as the weight glides close down your thighs.", "Once you feel a strong hamstring stretch, drive your hips forward to stand tall."],
            tips: ["练的是腘绳肌和臀，不是腰"],
            enTips: ["Focus on pushing your hips back rather than bending forward from your lower back."]
        ),
        LibEx(
            name: "臀推", enName: "Hip Thrust", part: "腿", assist: [],
            equip: "杠铃 · 平凳", enEquip: "Barbell · Flat Bench",
            steps: ["上背靠在凳边，杠放在髋部（垫个垫子）", "脚踩实，用臀把髋推起到身体成一条直线", "顶峰夹臀 1 秒，慢慢放下"],
            enSteps: ["Rest your upper back against a bench with a padded barbell across your hips.", "Plant your feet so shins are vertical at the top, and drive your hips up until torso is level.", "Squeeze your glutes hard for 1 second, then lower under control."],
            tips: ["下巴微收，别过度挺腰"],
            enTips: ["Keep your chin tucked and ribs down to avoid hyperextending your lower back."]
        ),
        LibEx(
            name: "腿弯举", enName: "Leg Curl", part: "腿", assist: [],
            equip: "腿弯举机", enEquip: "Leg Curl Machine",
            steps: ["趴或坐在器械上，垫子压在脚踝上方", "屈膝把垫子勾向臀部", "慢慢放回"],
            enSteps: ["Adjust the pad just above your heels on a lying or seated leg curl machine.", "Curl your legs smoothly through a full range of motion.", "Return the weight slowly without letting the stack slam."],
            tips: ["放回时控制速度"],
            enTips: ["Control the eccentric phase and keep your hips pressed into the pad."]
        ),
        LibEx(
            name: "腿屈伸", enName: "Leg Extension", part: "腿", assist: [],
            equip: "腿屈伸机", enEquip: "Leg Extension Machine",
            steps: ["坐好，垫子在脚踝前侧", "伸膝把腿抬直", "顶峰停 1 秒，慢慢放下"],
            enSteps: ["Sit with your knees aligned with the machine pivot and the pad over your lower shins.", "Extend your knees smoothly until your legs are straight.", "Pause for 1 second at the top, then lower under control."],
            tips: ["膝盖不舒服就减重、减小幅度"],
            enTips: ["If you feel knee discomfort, lower the load and adjust the range of motion."]
        ),
        LibEx(
            name: "保加利亚分腿蹲", enName: "Bulgarian Split Squat", part: "腿", assist: [],
            equip: "哑铃 · 凳子", enEquip: "Dumbbells · Bench",
            steps: ["后脚脚背放在凳子上，前脚向前一大步", "身体下沉到前腿大腿接近水平", "前脚发力站起"],
            enSteps: ["Place the top of your back foot on a bench and take a long stance forward.", "Lower straight down until your front thigh is roughly parallel to the floor.", "Drive through your front foot to stand back up."],
            tips: ["身体前倾多练臀，直立多练股四头"],
            enTips: ["A slight forward torso lean shifts focus to glutes; staying upright hits quads harder."]
        ),
        LibEx(
            name: "提踵", enName: "Calf Raise", part: "腿", assist: [],
            equip: "器械/台阶", enEquip: "Machine / Step",
            steps: ["前脚掌站在台阶边缘", "脚跟尽量往下放", "踮到最高，停 1 秒"],
            enSteps: ["Stand with the balls of your feet on the edge of a step or calf block.", "Lower your heels all the way down into a full stretch.", "Press up onto your toes as high as possible and pause for 1 second."],
            tips: ["小腿要全程幅度才有效"],
            enTips: ["Avoid bouncing—pause briefly at the bottom stretch for better calf growth."]
        ),

        // 手臂 Arms
        LibEx(
            name: "二头弯举", enName: "Bicep Curl", part: "手臂", assist: [],
            equip: "杠铃/哑铃", enEquip: "Barbell / Dumbbells",
            steps: ["站立，掌心向前，大臂贴紧身体", "屈肘把重量举到肩前", "慢慢放下到手臂伸直"],
            enSteps: ["Stand tall with palms facing forward and upper arms tucked by your sides.", "Curl the weight up toward your shoulders by bending only at the elbows.", "Lower slowly all the way back to full extension."],
            tips: ["别甩身体，大臂别往前跑"],
            enTips: ["Don't swing your torso or let your elbows drift forward."]
        ),
        LibEx(
            name: "锤式弯举", enName: "Hammer Curl", part: "手臂", assist: [],
            equip: "哑铃", enEquip: "Dumbbells",
            steps: ["掌心相对握哑铃", "屈肘举到肩前", "慢慢放下"],
            enSteps: ["Hold dumbbells at your sides with palms facing each other (neutral grip).", "Curl the weights up while keeping your elbows steady.", "Lower slowly back to full extension."],
            tips: ["顺便练到小臂和肱肌，手臂看起来更粗"],
            enTips: ["Targets the brachialis and forearms, adding thickness to your arms."]
        ),
        LibEx(
            name: "三头下压", enName: "Triceps Pushdown", part: "手臂", assist: [],
            equip: "绳索", enEquip: "Cable Machine",
            steps: ["面对龙门架，大臂贴紧身体", "伸肘把把手压到大腿前", "慢慢回到小臂与地面平行"],
            enSteps: ["Face the cable stack and pin your upper arms against your sides.", "Extend your elbows to press the handle down until your arms are straight.", "Return slowly under control until forearms are slightly above parallel."],
            tips: ["只动小臂，大臂不动"],
            enTips: ["Keep your elbows locked in place—only your forearms should move."]
        ),
        LibEx(
            name: "窄距卧推", enName: "Close-Grip Bench Press", part: "手臂", assist: ["胸"],
            equip: "杠铃 · 平凳", enEquip: "Barbell · Flat Bench",
            steps: ["握距与肩同宽", "杠落到胸下方，手肘贴近身体", "推起"],
            enSteps: ["Grip the barbell about shoulder-width apart.", "Lower the bar to your lower chest while keeping elbows tucked close to your ribs.", "Press straight back up, locking out through the triceps."],
            tips: ["握得太窄会伤手腕"],
            enTips: ["Avoid gripping narrower than shoulder-width to prevent unnecessary wrist strain."]
        ),
        LibEx(
            name: "过头臂屈伸", enName: "Overhead Triceps Extension", part: "手臂", assist: [],
            equip: "哑铃/绳索", enEquip: "Dumbbell / Cable",
            steps: ["双手握哑铃举过头顶", "屈肘把哑铃放到脑后", "伸肘推回头顶"],
            enSteps: ["Hold a dumbbell or cable overhead with arms extended.", "Bend your elbows to lower the weight behind your head into a deep stretch.", "Extend your elbows to press the weight back up."],
            tips: ["拉伸位练三头长头，效果好"],
            enTips: ["The overhead position stretches the long head of the triceps for great hypertrophy."]
        ),

        // 腹肌 Abs
        LibEx(
            name: "卷腹", enName: "Crunch", part: "腹肌", assist: [],
            equip: "徒手 · 垫子", enEquip: "Bodyweight · Mat",
            steps: ["仰卧屈膝，双手放耳侧", "腹部发力把肩胛抬离地面", "停 1 秒，慢慢放下"],
            enSteps: ["Lie on your back with knees bent and fingertips lightly by your ears.", "Curl your ribs toward your pelvis to lift your shoulder blades off the mat.", "Hold for 1 second at the top, then lower slowly."],
            tips: ["别用手拉脖子，下巴和胸口留一拳"],
            enTips: ["Don't pull on your neck—keep a fist-sized gap between chin and chest."]
        ),
        LibEx(
            name: "悬垂举腿", enName: "Hanging Leg Raise", part: "腹肌", assist: [],
            equip: "单杠", enEquip: "Pull-Up Bar",
            steps: ["双手抓杠悬垂", "收腹把腿举到水平或更高", "慢慢放下，别晃"],
            enSteps: ["Hang from a pull-up bar with straight arms and engaged shoulders.", "Curl your pelvis up as you raise your legs to parallel or higher.", "Lower smoothly without swinging."],
            tips: ["骨盆往上卷才练到下腹，只抬腿主要是髂腰肌"],
            enTips: ["Tuck your pelvis at the top to hit your abs rather than just your hip flexors."]
        ),
        LibEx(
            name: "平板支撑", enName: "Plank", part: "腹肌", assist: ["肩"],
            equip: "徒手 · 垫子", enEquip: "Bodyweight · Mat",
            steps: ["小臂撑地，肘在肩正下方", "身体从头到脚一条直线", "收紧腹部和臀部，保持"],
            enSteps: ["Rest on your forearms with elbows directly beneath your shoulders.", "Form a straight line from head to heels.", "Brace your abs and squeeze your glutes while breathing steadily."],
            tips: ["塌腰或撅屁股就停，质量比时间重要"],
            enTips: ["Stop as soon as your lower back sags or hips pike up—form beats duration."]
        ),
        LibEx(
            name: "健腹轮", enName: "Ab Wheel Rollout", part: "腹肌", assist: ["背", "肩"],
            equip: "健腹轮", enEquip: "Ab Wheel",
            steps: ["跪姿双手握轮", "腹部收紧慢慢往前推", "推到能控制的最远处，再收回来"],
            enSteps: ["Kneel on a mat gripping the ab wheel directly below your shoulders.", "Tuck your pelvis, brace your core, and roll forward slowly.", "Go only as far as you can without arching your lower back, then pull back in."],
            tips: ["腰不要塌，刚开始推短一点"],
            enTips: ["Never let your lower back collapse—start with shorter rollouts."]
        ),
        LibEx(
            name: "绳索卷腹", enName: "Cable Crunch", part: "腹肌", assist: [],
            equip: "绳索", enEquip: "Cable Rope",
            steps: ["跪在龙门架前，双手握绳放头两侧", "卷腹把手肘往大腿方向带", "慢慢回到起始"],
            enSteps: ["Kneel in front of a high cable with the rope held beside your temples.", "Round your spine to crunch your elbows down toward your thighs.", "Return slowly while keeping tension on your abs."],
            tips: ["是脊柱往下卷，不是屁股往后坐"],
            enTips: ["Keep your hips still—flex your spine rather than hinging at the hips."]
        ),
        LibEx(
            name: "俄罗斯转体", enName: "Russian Twist", part: "腹肌", assist: [],
            equip: "徒手/哑铃", enEquip: "Bodyweight / Dumbbell",
            steps: ["坐姿，身体稍后仰，双脚离地或踩地", "上身左右转动，手跟着到身体两侧", "左右算一次"],
            enSteps: ["Sit with knees bent, lean back slightly, and keep heels planted or lifted.", "Rotate your ribcage smoothly from side to side.", "Count one rep after rotating both left and right."],
            tips: ["转的是胸口，不只是甩手"],
            enTips: ["Rotate your torso and shoulders—don't just wave your arms side to side."]
        ),
    ]
}

/// 按器械筛选。动作自带的器械写法不一（「杠铃 · 平凳」「龙门架」），这里归成六类
enum EquipKind: String, CaseIterable, Identifiable {
    case barbell, dumbbell, cable, machine, smith, bodyweight
    var id: String { rawValue }
    static let key = "xt.libEquip"

    var title: String {
        switch self {
        case .barbell: return String(localized: "Barbell")
        case .dumbbell: return String(localized: "Dumbbell")
        case .cable: return String(localized: "Cable")
        case .machine: return String(localized: "Machine")
        case .smith: return String(localized: "Smith")
        case .bodyweight: return String(localized: "No Equipment")
        }
    }

    /// 存进自建动作里的中文写法
    var stored: String {
        switch self {
        case .barbell: return "杠铃"
        case .dumbbell: return "哑铃"
        case .cable: return "绳索"
        case .machine: return "器械"
        case .smith: return "史密斯"
        case .bodyweight: return "徒手"
        }
    }

    static func kinds(of equip: String) -> Set<EquipKind> {
        var out = Set<EquipKind>()
        if equip.contains("史密斯") { out.insert(.smith) }
        if equip.contains("杠铃"), !equip.contains("杠铃片") || equip.contains("杠铃/") { out.insert(.barbell) }
        if equip.contains("哑铃") { out.insert(.dumbbell) }
        if equip.contains("绳索") || equip.contains("龙门架") { out.insert(.cable) }
        if equip.contains("徒手") || equip.contains("单杠") || equip.contains("双杠") { out.insert(.bodyweight) }
        if (equip.contains("机") && !equip.contains("史密斯")) || equip.contains("器械") { out.insert(.machine) }
        return out.isEmpty ? [.machine] : out
    }
}

// 动作库列表
struct ExerciseLibView: View {
    @State private var q = ""
    @State private var part = ""
    @AppStorage(EquipKind.key) private var equip = ""
    @State private var path: [LibEx] = []
    @State private var creating = false
    @State private var mineTick = 0
    @EnvironmentObject private var store: Store
    @State private var ownCount = 0        // 自己写的动作有几个
    @State private var showOwn = false
    /// 作为底栏页面时自己带导航栈；从别处推进来时用外面的
    var standalone = false

    init(standalone: Bool = false) { self.standalone = standalone }

    private var shown: [LibEx] {
        let _ = mineTick
        let mine = CustomExerciseStore.all.reversed().map(\.libEx)
        let own = Set(mine.map(\.name))
        return (mine + ExerciseLib.all.filter { !own.contains($0.name) }).filter { x in
            (part.isEmpty || x.part == part)
                && (EquipKind(rawValue: equip).map { EquipKind.kinds(of: x.equip).contains($0) } ?? true)
                && ExerciseLib.matches(x, q)
        }
    }

    var body: some View {
        if standalone {
            NavigationStack(path: $path) {
                content.navigationDestination(for: LibEx.self) { ExerciseDetail(ex: $0) }
            }
            .onAppear {
                if DemoMode.screen == "exlib-detail", path.isEmpty, let sq = ExerciseLib.find("深蹲") { path = [sq] }
                if DemoMode.screen == "exlib-new" { creating = true }
                if DemoMode.screen == "exlib-mine" || DemoMode.screen == "exlib-replace" { showOwn = true }
            }
        } else {
            content
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(ExerciseLib.all.count) exercises in 3D")
                    .font(.system(size: 15)).foregroundStyle(.secondary)
                    .padding(.horizontal, 16).padding(.top, -8)
                if ownCount > 0, q.isEmpty {
                    Button { Haptic.tap(); showOwn = true } label: {
                        ReplaceEntryRow(
                            title: AppLang.isChinese ? "\(ownCount) 个动作是自己写的" : "\(ownCount) of your own \(ownCount == 1 ? "exercise" : "exercises")",
                            sub: String(localized: "Swap in library ones to get the 3D demo")
                        )
                    }
                    .buttonStyle(PressScale())
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("exlibMineButton")
                }
                GraySegments(
                    options: [("", String(localized: "All"))] + Parts.strength.map { ($0, Parts.display($0)) },
                    selection: $part
                )
                .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        equipTab("", String(localized: "All Equipment"))
                        ForEach(EquipKind.allCases) { equipTab($0.rawValue, $0.title) }
                    }
                    .padding(.horizontal, 20)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(shown) { x in
                        if standalone {
                            NavigationLink(value: x) { ExerciseTile(ex: x) }.buttonStyle(PressScale())
                        } else {
                            NavigationLink { ExerciseDetail(ex: x) } label: { ExerciseTile(ex: x) }.buttonStyle(PressScale())
                        }
                    }
                }
                .padding(.horizontal, 16)
                if shown.isEmpty {
                    VStack(spacing: 14) {
                        Text("No matching exercises").font(.system(size: 15)).foregroundStyle(.secondary)
                        Button("Create Your Own") { creating = true }
                            .font(.system(size: 15, weight: .semibold)).tint(Theme.accent)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 40)
                }
                ExerciseCredits().padding(.horizontal, 20).padding(.top, 12)
            }
            .padding(.bottom, 110)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(PageBackground())
        .searchable(text: $q, prompt: "Search exercises")
        .navigationTitle("Exercise Library")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Haptic.tap(); creating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New Exercise")
                    .accessibilityIdentifier("exlibNewButton")
            }
        }
        .sheet(isPresented: $creating) {
            CustomExerciseEditor(suggestedName: q) { _ in mineTick += 1 }
        }
        .navigationDestination(isPresented: $showOwn) { MyExercisesPage() }
        .onAppear { mineTick += 1 }
        .task(id: "\(store.rev)-\(mineTick)-\(showOwn)") { ownCount = ExerciseReplace.mine(in: store).count }
        .trackPerfPage("动作库")
    }

    /// 上次选的器械会记住
    private func equipTab(_ id: String, _ title: String) -> some View {
        let on = equip == id
        return Button {
            Haptic.tap()
            withAnimation(.snappy) { equip = id }
        } label: {
            Text(verbatim: title)
                .font(.system(size: 15, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Color.primary : Color.secondary)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 数据和动画来源（CC BY 4.0 要求署名带链接）
struct ExerciseCredits: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Exercise data by [MoveKit](https://movekit.com), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Changes were made.")
            Text("3D animations: [free-exercise-3d](https://github.com/webmatehq/free-exercise-3d) (CC0)")
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .tint(Color.secondary)
    }
}

/// 动作库里的一张小卡：动作图 + 名字 + 器械
struct ExerciseTile: View {
    let ex: LibEx
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { ExercisePoster(name: ex.name, initialSize: 34) }
                .clipped()
            Text(ex.displayName).font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                .padding(.horizontal, 14).padding(.top, 10)
            Text(verbatim: ex.displayEquip.components(separatedBy: " · ").first ?? ex.displayEquip)
                .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                .padding(.horizontal, 14).padding(.top, 2).padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(scheme == .dark ? Color(hex: 0x1C1C1E) : .white)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("exerciseTile_\(ex.name)")
    }
}

/// 详情页顶上的动画：循环播放，可以放慢、暂停。没有动画的动作显示占位图
struct ExerciseLoopCard: View {
    let name: String
    @State private var playing = true
    @State private var slow = false

    var body: some View {
        let custom = CustomExerciseStore.find(name) != nil
        let hasVideo = custom ? CustomExerciseStore.videoURL(for: name) != nil : ExerciseArtLib.item(for: name) != nil
        Color.clear
            .aspectRatio(1.18, contentMode: .fit)
            .overlay { ExerciseLoop(name: name, playing: playing, rate: slow ? 0.5 : 1, fill: true) }
            .overlay(alignment: .bottom) {
                if hasVideo {
                    HStack(spacing: 8) {
                        if !custom {
                            Text("Red is the working muscle").font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { Haptic.tap(); slow.toggle() } label: {
                            Text(verbatim: slow ? "0.5×" : "1×").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                                .frame(width: 48, height: 36).background(.ultraThinMaterial, in: Capsule())
                        }
                        .accessibilityIdentifier("exerciseStageSpeed")
                        Button { Haptic.tap(); playing.toggle() } label: {
                            Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 14, weight: .semibold))
                                .frame(width: 36, height: 36).background(.ultraThinMaterial, in: Circle())
                        }
                        .accessibilityLabel(playing ? Text("Pause") : Text("Play"))
                    }
                    .buttonStyle(.plain)
                    .padding(14)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .accessibilityIdentifier("exerciseStage3D")
    }
}

// 动作详情：练哪块（人体图高亮）、要领、注意、我的记录、看视频
struct ExerciseDetail: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var replacing = false
    @State private var replaced: LibEx? = nil   // 刚换成的动作库动作，这一页直接变成它
    @State private var undo: UndoItem? = nil
    @State private var tick = 0
    private let given: LibEx

    init(ex: LibEx) { given = ex }

    /// 自己建的动作改完马上显示新内容
    private var ex: LibEx { let _ = tick; return replaced ?? CustomExerciseStore.find(given.name)?.libEx ?? given }

    private var mine: [(String, Exercise)] {
        store.sorted.compactMap { w in
            w.exercises.first {
                $0.name == ex.name
                    || $0.name.lowercased() == ex.enName.lowercased()
                    || DataVocab.englishToChineseExercise[$0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] == ex.name
            }.map { (w.date, $0) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ExerciseLoopCard(name: ex.name).id(tick)
                if CustomExerciseStore.find(ex.name) != nil {
                    Button { Haptic.tap(); replacing = true } label: {
                        ReplaceEntryRow(title: String(localized: "Replace with a Library Exercise"), sub: String(localized: "Past workouts come along"))
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("detailReplaceButton")
                }
                muscleCard
                if !ex.displaySteps.isEmpty || !ex.displayTips.isEmpty { howToCard }
                historyCard
                formVideosCard
            }
            .padding(16)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(ex.displayName)
        .toolbar {
            if CustomExerciseStore.find(ex.name) != nil {
                ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
            }
        }
        .safeAreaInset(edge: .bottom) { UndoBar(item: $undo).padding(.bottom, 8) }
        .sheet(isPresented: $replacing) {
            ReplaceExerciseSheet(from: ex.name) { r in
                replaced = ExerciseLib.official(r.to)
                tick += 1
                undo = UndoItem(message: r.message) { r.undo(); replaced = nil; tick += 1 }
            }
        }
        .sheet(isPresented: $editing) {
            CustomExerciseEditor(editing: CustomExerciseStore.find(ex.name)) { saved in
                // 改了名字或删掉了：这一页对不上了，退回列表
                if saved?.name == ex.name { tick += 1 } else { dismiss() }
            }
        }
        .trackPerfPage("动作详情")
    }

    private var muscleCard: some View {
        let lv: (String) -> Double = { p in p == ex.part ? 1 : (ex.assist.contains(p) ? 0.35 : 0) }
        return HStack(spacing: 18) {
            VStack(spacing: 4) { BodyFigure(back: false, level: lv).frame(width: 100, height: 200); Text("Front").font(.caption).foregroundStyle(.secondary) }
            VStack(spacing: 4) { BodyFigure(back: true, level: lv).frame(width: 100, height: 200); Text("Rear").font(.caption).foregroundStyle(.secondary) }
            VStack(alignment: .leading, spacing: 10) {
                tag(String(localized: "Primary"), Parts.display(ex.part), Parts.color(ex.part))
                if !ex.assist.isEmpty {
                    tag(String(localized: "Secondary"), DataVocab.partsJoined(ex.assist, separator: AppLang.isChinese ? "、" : ", "), .secondary)
                }
                tag(String(localized: "Equipment"), ex.displayEquip, .secondary)
            }
        }
        .frame(maxWidth: .infinity).card()
    }

    private var howToCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How to Perform").font(.title3.bold())
            ForEach(Array(ex.displaySteps.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.white)
                        .frame(width: 22, height: 22).background(Circle().fill(Parts.color(ex.part)))
                    Text(s).font(.subheadline)
                }
            }
            if !ex.displayTips.isEmpty {
                Divider()
                ForEach(ex.displayTips, id: \.self) { t in
                    Label(t, systemImage: "exclamationmark.triangle.fill").font(.subheadline)
                        .symbolRenderingMode(.multicolor)
                }
            }
        }
        .card()
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("My History").font(.title3.bold())
            if mine.isEmpty {
                Text("You haven't logged this exercise yet").font(.subheadline).foregroundStyle(.secondary)
            } else {
                let best = mine.map { $0.1.best }.max() ?? 0
                let exLb = WU.lb(for: ex.name)
                let exUnit = WU.symbol(for: ex.name)
                HStack {
                    StatTile(value: WU.displayText(best, inLb: exLb) + exUnit, label: String(localized: "Best Lift"))
                    StatTile(value: "\(mine.count)", label: String(localized: "Sessions"))
                    StatTile(value: Day.shortDate(mine[0].0), label: String(localized: "Last"))
                }
                ForEach(mine.prefix(3), id: \.0) { d, x in
                    HStack {
                        Text(Day.shortDate(d)).font(.subheadline.bold()).monospacedDigit().frame(width: 56, alignment: .leading)
                        SetsInkLine(x: x, text: setsText(x)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .card()
    }

    private var formVideosCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Form Videos").font(.title3.bold())
            if AppLang.isChinese {
                Text(verbatim: "跳到抖音或 B 站搜这个动作的教学视频").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    douyinSearchButton
                    videoButton("B 站", "tv.fill", Color(hex: 0xfb7299),
                                app: "bilibili://search?keyword=", web: "https://search.bilibili.com/all?keyword=")
                }
            } else {
                Text("Search YouTube for form guides on this exercise").font(.caption).foregroundStyle(.secondary)
                if let yt = DataVocab.youtubeSearchURL(for: ex.name) {
                    Button { openURL(yt) } label: {
                        Label("Search on YouTube", systemImage: "play.rectangle.fill")
                            .font(.subheadline.bold()).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(Capsule().fill(Color(hex: 0xff0000)))
                    }
                    .buttonStyle(PressScale())
                }
            }
        }
        .card()
    }

    private var douyinSearchButton: some View {
        let query = ex.name + " 教学"
        let fallback = "https://www.douyin.com/search/" + (query.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")
        return Button {
            Haptic.tap()
            DouyinLink.open(raw: fallback, name: query)
        } label: {
            Label {
                Text(verbatim: "抖音")
            } icon: {
                Image(systemName: "play.rectangle.fill")
            }
            .font(.subheadline.bold()).foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(Capsule().fill(Color.black))
        }
        .buttonStyle(PressScale())
    }

    private func tag(_ k: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.caption).foregroundStyle(.secondary)
            Text(v).font(.subheadline.bold()).foregroundStyle(c)
        }
    }

    private func videoButton(_ t: String, _ icon: String, _ c: Color, app: String, web: String) -> some View {
        Button {
            let q = (ex.name + " 教学").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let u = URL(string: app + q) {
                openURL(u) { ok in if !ok, let w = URL(string: web + q) { openURL(w) } }
            }
        } label: {
            Label(String(t), systemImage: icon).font(.subheadline.bold()).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 40).background(Capsule().fill(c))
        }
        .buttonStyle(PressScale())
    }
}

// 从训练页点 ⓘ 打开
struct ExerciseInfoSheet: View {
    let ex: LibEx
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ExerciseDetail(ex: ex)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.bold() } }
        }
    }
}
