//
//  LanguagePack+ChineseFoodWords.swift
//  FernletDomainModel
//
//  Chinese food words → the English words the USDA catalog names them by. Read by `FoodQueryTranslation`;
//  see `FoodWordTable` for the rules the words keep.
//
//  Keys are single unbroken Chinese words, as `ChineseTextSpacing` cuts them out of typed text. Values are FROZEN
//  ENGLISH MATCHING INPUTS: never localize one, a translated value matches nothing. An empty value drops the word.
//  Units and measure words stand here too: a food search reads "一杯牛奶" as "1 cup milk".
//  A dish stands under its own name where its parts would read wrong ("炒饭" is fried rice, not "fried" + "meal").
//
//  A first list written by the model (2026-12-30): mainland everyday foods and dishes, not read by a Chinese
//  speaker, and far shorter than the Spanish table. A food not listed is searched as it was typed.
//

import Foundation

extension LanguagePack {
    /// Chinese food words: 537, mainland usage; no second region.
    static let chineseFoodWords = FoodWordTable(
        common: chineseCommonFoodWords, regional: [:], defaultRegion: "CN"
    )

    /// Food words every Simplified Chinese reader reads alike.
    static let chineseCommonFoodWords: [String: String] = [
        "一些": "", "一点": "", "三文鱼": "salmon", "三明治": "sandwich", "三杯鸡": "chicken braised", "丝瓜": "luffa",
        "个": "", "中": "", "中等": "", "串": "", "乌冬面": "noodles udon", "乌龙茶": "tea oolong", "了": "",
        "云吞": "wonton", "五花肉": "pork belly", "五香": "five spice", "亚麻籽": "flaxseed", "些": "", "人份": "serving",
        "份": "serving", "低脂": "lowfat", "低脂牛奶": "milk lowfat", "克": "g", "全脂": "whole", "全脂牛奶": "milk whole",
        "全麦": "whole wheat", "全麦面包": "bread whole wheat", "八角": "star anise", "公克": "g", "公升": "", "公斤": "kg",
        "冬瓜": "winter melon", "冰淇淋": "ice cream", "冰糖": "sugar rock", "冷冻": "frozen", "凉拌": "salad",
        "凉拌黄瓜": "cucumber salad", "凉面": "noodles cold", "凤梨": "pineapple", "刺身": "sashimi", "加餐": "snack",
        "勺": "tablespoon", "包": "", "包子": "bun steamed pork", "包菜": "cabbage", "千克": "kg", "升": "",
        "午餐": "lunch", "午餐肉": "luncheon meat", "半": "half", "南瓜": "pumpkin", "南瓜子": "pumpkin seeds",
        "卡布奇诺": "coffee cappuccino", "卤": "braised", "卷心菜": "cabbage", "叉烧": "pork barbecued", "双份": "double",
        "只": "", "可乐": "cola", "可颂": "croissant", "吃": "", "吃了": "", "吐司": "bread toast", "吞拿鱼": "tuna",
        "听": "can", "味噌汤": "soup miso", "味精": "msg", "和牛": "beef wagyu", "咖啡": "coffee", "咖喱": "curry",
        "咸鸭蛋": "egg duck salted", "哈密瓜": "cantaloupe", "啤酒": "beer", "喝": "", "喝了": "", "四季豆": "green beans",
        "回锅肉": "pork twice cooked", "土司": "bread toast", "土豆": "potato", "圣女果": "tomato cherry",
        "地三鲜": "eggplant potato pepper stir fried", "地瓜": "sweet potato", "块": "piece", "坚果": "nuts mixed",
        "培根": "bacon", "夜宵": "snack", "大": "", "大勺": "tablespoon", "大匙": "tablespoon", "大白菜": "cabbage napa",
        "大米": "rice white", "大葱": "scallion", "大蒜": "garlic", "大虾": "shrimp", "头": "", "奇亚籽": "chia seeds",
        "奇异果": "kiwi", "奶": "milk", "奶油": "cream", "奶粉": "milk dry", "奶茶": "milk tea", "奶酪": "cheese",
        "姜": "ginger", "嫩豆腐": "tofu soft", "安士": "oz", "宫保鸡丁": "chicken kung pao", "寿司": "sushi", "小": "",
        "小勺": "teaspoon", "小匙": "teaspoon", "小番茄": "tomato cherry", "小白菜": "bok choy", "小笼包": "dumpling soup",
        "小米": "millet", "小米粥": "millet cooked", "小葱": "scallion", "小龙虾": "crayfish", "山楂": "hawthorn",
        "山药": "yam", "巧克力": "chocolate", "希腊酸奶": "yogurt greek", "带鱼": "fish hairtail", "年糕": "rice cake",
        "开心果": "pistachios", "张": "", "彩椒": "pepper sweet", "意大利面": "spaghetti", "意面": "spaghetti", "我的": "",
        "扁豆": "lentils", "扇贝": "scallop", "把": "", "披萨": "pizza", "拉面": "noodles ramen", "拿铁": "coffee latte",
        "挂面": "noodles wheat", "排骨": "pork ribs", "料酒": "cooking wine", "斤": "", "新鲜": "",
        "方便面": "noodles instant", "无盐": "unsalted", "无糖": "unsweetened", "无花果": "fig", "早餐": "breakfast",
        "春卷": "spring roll", "晚餐": "dinner", "月饼": "mooncake", "有机": "", "木瓜": "papaya",
        "木耳": "mushrooms wood ear", "朵": "", "李子": "plum", "杏": "apricot", "杏仁": "almonds",
        "杏仁奶": "almond milk", "杏鲍菇": "mushrooms king oyster", "条": "", "杯": "cup", "松子": "pine nuts", "枚": "",
        "果汁": "juice", "果酱": "jam", "枣": "jujube", "柚子": "pomelo", "柠檬": "lemon", "柿子": "persimmon",
        "树莓": "raspberries", "栗子": "chestnuts", "核桃": "walnuts", "根": "", "桂皮": "cinnamon", "桃": "peach",
        "桃子": "peach", "桔子": "tangerine", "梨": "pear", "棵": "", "椰奶": "coconut milk", "椰子": "coconut",
        "椰子水": "coconut water", "榛子": "hazelnuts", "榴莲": "durian", "樱桃": "cherries", "橄榄油": "oil olive",
        "橘子": "tangerine", "橙子": "orange", "橙汁": "juice orange", "段": "", "比萨": "pizza", "毛豆": "edamame",
        "毫克": "mg", "毫升": "ml", "水": "water", "水煮": "boiled", "水煮蛋": "egg boiled", "水饺": "dumpling",
        "汉堡": "hamburger", "汉堡包": "hamburger", "汤": "soup", "汤勺": "tablespoon", "汤匙": "tablespoon",
        "汤圆": "rice ball sweet", "汽水": "soda", "沙丁鱼": "sardine", "沙拉": "salad", "沙拉酱": "salad dressing",
        "河粉": "noodles rice flat", "油": "oil", "油条": "fried dough", "油炸": "fried", "油菜": "bok choy",
        "泡面": "noodles instant", "洋葱": "onion", "浓缩咖啡": "coffee espresso", "海带": "seaweed kelp",
        "海苔": "seaweed", "液量盎司": "oz", "淀粉": "cornstarch", "淡奶油": "cream heavy", "清蒸": "steamed", "火腿": "ham",
        "火锅": "hot pot", "火龙果": "dragon fruit", "炒": "stir fried", "炒蛋": "egg scrambled",
        "炒青菜": "bok choy stir fried", "炒面": "noodles fried", "炒饭": "rice fried", "炒鸡蛋": "egg scrambled",
        "炖": "stewed", "炸": "fried", "炸鸡": "chicken fried", "点": "", "炼乳": "milk condensed", "烤": "roasted",
        "烤鸡": "chicken roasted", "烤鸭": "duck roasted", "烧卖": "dumpling shumai", "烧烤": "barbecue",
        "烧烤的": "grilled", "烧饼": "flatbread sesame", "热狗": "hot dog", "煎": "pan fried", "煎蛋": "egg fried",
        "煎饺": "dumpling fried", "煎饼": "crepe", "煎饼果子": "crepe egg", "煮": "boiled", "煮鸡蛋": "egg boiled",
        "熟": "cooked", "燕麦": "oats", "燕麦奶": "oat milk", "燕麦片": "oatmeal", "燕麦粥": "oatmeal cooked",
        "爆米花": "popcorn", "片": "slice", "牛": "beef", "牛奶": "milk", "牛排": "beef steak", "牛油果": "avocado",
        "牛肉": "beef", "牛肉干": "beef jerky", "牛肉末": "beef ground", "牛肉面": "soup beef noodle",
        "牛肉馅": "beef ground", "牛腩": "beef brisket", "牛角包": "croissant", "牡蛎": "oyster", "猕猴桃": "kiwi",
        "猪": "pork", "猪排": "pork chop", "猪油": "lard", "猪肉": "pork", "猪肉末": "pork ground",
        "猪里脊": "pork tenderloin", "玉米": "corn", "玉米粒": "corn kernels", "玻璃杯": "glass", "珍珠奶茶": "milk tea boba",
        "瓜子": "sunflower seeds", "瓣": "", "瓶": "bottle", "甜椒": "pepper sweet", "甜瓜": "melon", "生": "raw",
        "生姜": "ginger", "生抽": "soy sauce", "生菜": "lettuce", "生蚝": "oyster", "生鱼片": "sashimi", "番茄": "tomato",
        "番茄炒蛋": "egg scrambled tomato", "番茄蛋汤": "soup tomato egg", "番茄酱": "ketchup", "白米饭": "rice white cooked",
        "白粥": "congee", "白糖": "sugar", "白菜": "cabbage chinese", "白萝卜": "radish daikon", "白葡萄酒": "wine white",
        "白酒": "liquor baijiu", "白面包": "bread white", "白饭": "rice white cooked", "百香果": "passion fruit", "的": "",
        "皮蛋": "egg preserved", "盎司": "oz", "盐": "salt", "盒": "", "盘": "plate", "石榴": "pomegranate",
        "矿泉水": "water bottled", "碗": "bowl", "碟": "plate", "磅": "lb", "秋葵": "okra", "空心菜": "water spinach",
        "章鱼": "octopus", "竹笋": "bamboo shoots", "笋": "bamboo shoots", "米粉": "noodles rice",
        "米线": "noodles rice", "米饭": "rice white cooked", "粉丝": "noodles bean thread", "粒": "", "粥": "congee",
        "粽子": "rice dumpling", "糖": "sugar", "糖果": "candy", "糖醋里脊": "pork sweet and sour", "糙米": "rice brown",
        "糙米饭": "rice brown cooked", "糯米": "rice glutinous", "紫菜": "seaweed laver", "紫菜蛋花汤": "soup seaweed egg",
        "紫薯": "sweet potato purple", "红枣": "jujube dried", "红烧": "braised", "红烧肉": "pork belly braised",
        "红糖": "sugar brown", "红茶": "tea black", "红薯": "sweet potato", "红豆": "adzuki beans", "红酒": "wine red",
        "绿茶": "tea green", "绿豆": "mung beans", "罐": "can", "罗非鱼": "tilapia", "羊排": "lamb chop", "羊肉": "lamb",
        "羊肉串": "lamb skewer", "美式": "coffee americano", "美式咖啡": "coffee americano", "羽衣甘蓝": "kale",
        "老抽": "soy sauce dark", "老豆腐": "tofu firm", "肉包": "bun steamed pork", "肉末": "pork ground",
        "肉桂": "cinnamon", "肉馅": "pork ground", "肥牛": "beef sliced", "胡椒": "pepper black", "胡萝卜": "carrot",
        "脱脂": "nonfat", "脱脂牛奶": "milk nonfat", "腊肠": "sausage chinese", "腐竹": "tofu skin", "腰果": "cashews",
        "芋头": "taro", "芒果": "mango", "芝士": "cheese", "芝麻": "sesame seeds", "芝麻油": "oil sesame",
        "芝麻酱": "sesame paste", "芦笋": "asparagus", "花卷": "bread steamed", "花椒": "sichuan pepper",
        "花生": "peanuts", "花生油": "oil peanut", "花生酱": "peanut butter", "花菜": "cauliflower", "芹菜": "celery",
        "苏打饼干": "crackers", "苦瓜": "bitter melon", "苹果": "apple", "苹果汁": "juice apple", "茄子": "eggplant",
        "茶": "tea", "茶匙": "teaspoon", "茶叶蛋": "egg boiled", "茼蒿": "greens chrysanthemum", "草莓": "strawberries",
        "草鱼": "carp", "荔枝": "lychee", "荞麦面": "noodles soba", "荷兰豆": "snow peas", "荷包蛋": "egg fried",
        "莲藕": "lotus root", "菜包": "bun steamed vegetable", "菜籽油": "oil canola", "菜花": "cauliflower",
        "菠菜": "spinach", "菠萝": "pineapple", "萝卜": "radish", "葡萄": "grapes", "葡萄干": "raisins", "葡萄酒": "wine",
        "葱": "scallion", "葱油饼": "pancake scallion", "葵花籽": "sunflower seeds", "蒜": "garlic", "蒸": "steamed",
        "蒸蛋": "egg steamed", "蓝莓": "blueberries", "蔬菜": "vegetables", "薯条": "french fries",
        "薯片": "potato chips", "藕": "lotus root", "藜麦": "quinoa", "蘑菇": "mushrooms", "虾": "shrimp",
        "虾仁": "shrimp", "蚝油": "oyster sauce", "蛋": "egg", "蛋清": "egg white", "蛋炒饭": "rice fried egg",
        "蛋白": "egg white", "蛋白棒": "protein bar", "蛋白粉": "protein powder whey", "蛋糕": "cake", "蛋黄": "egg yolk",
        "蛋黄酱": "mayonnaise", "蛤蜊": "clam", "蜂蜜": "honey", "螃蟹": "crab", "蟹": "crab", "蟹肉": "crab", "袋": "",
        "西兰花": "broccoli", "西柚": "grapefruit", "西瓜": "watermelon", "西红柿": "tomato",
        "西红柿炒鸡蛋": "egg scrambled tomato", "西葫芦": "zucchini", "西蓝花": "broccoli", "豆奶": "soy milk",
        "豆干": "tofu dried", "豆浆": "soy milk", "豆瓣酱": "bean paste chili", "豆腐": "tofu", "豆腐干": "tofu dried",
        "豆芽": "bean sprouts", "豆角": "green beans", "豌豆": "peas", "贝果": "bagel", "起司": "cheese",
        "车厘子": "cherries", "辣椒": "pepper hot", "辣椒酱": "sauce hot chili", "运动饮料": "sports drink",
        "通心粉": "macaroni", "酱油": "soy sauce", "酸奶": "yogurt", "酸辣汤": "soup hot and sour", "醋": "vinegar",
        "里脊": "pork tenderloin", "量杯": "cup", "金枪鱼": "tuna", "金针菇": "mushrooms enoki", "锅贴": "dumpling fried",
        "雪碧": "soda lemon lime", "雪糕": "ice cream", "零食": "snack", "青柠": "lime", "青椒": "pepper green",
        "青椒肉丝": "pork shredded pepper", "青菜": "bok choy", "青豆": "peas", "面": "noodles", "面包": "bread",
        "面条": "noodles", "面粉": "flour wheat", "韭菜": "chives chinese", "颗": "", "食用油": "oil vegetable",
        "饭": "rice cooked", "饺子": "dumpling", "饼": "pancake", "饼干": "cookies", "馄饨": "wonton",
        "馒头": "bread steamed", "香油": "oil sesame", "香肠": "sausage", "香菇": "mushrooms shiitake",
        "香菜": "cilantro", "香葱": "scallion", "香蕉": "banana", "马铃薯": "potato", "鱼": "fish", "鱼肉": "fish",
        "鱼香肉丝": "pork shredded garlic sauce", "鱿鱼": "squid", "鲈鱼": "bass", "鲑鱼": "salmon", "鲤鱼": "carp",
        "鳄梨": "avocado", "鳕鱼": "cod", "鸡": "chicken", "鸡块": "chicken nuggets", "鸡汤": "soup chicken",
        "鸡翅": "chicken wing", "鸡翅膀": "chicken wing", "鸡肉": "chicken", "鸡胸": "chicken breast",
        "鸡胸肉": "chicken breast", "鸡腿": "chicken thigh", "鸡腿肉": "chicken thigh", "鸡蛋": "egg", "鸡蛋白": "egg white",
        "鸭": "duck", "鸭肉": "duck", "鸭蛋": "egg duck", "鹅肉": "goose", "鹌鹑蛋": "egg quail", "鹰嘴豆": "chickpeas",
        "麦片": "cereal", "麻婆豆腐": "tofu mapo", "麻辣烫": "hot pot spicy", "黄油": "butter", "黄瓜": "cucumber",
        "黄豆": "soybeans", "黑咖啡": "coffee black", "黑巧克力": "chocolate dark", "黑胡椒": "pepper black",
        "黑豆": "black beans", "龙眼": "longan", "龙虾": "lobster"
    ]
}
