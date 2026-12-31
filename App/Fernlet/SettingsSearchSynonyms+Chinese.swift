// SettingsSearchSynonyms+Chinese.swift
// Simplified Chinese Settings search synonyms, in the word list's words
// (Docs/Handoff/Internal-Docs/Localization-zh-Hans-Glossary.md). The first synonym of each entry is its row's
// drafted Chinese title, so the words the person reads on the result row always find it. Chinese has no spaces:
// each synonym is one token, found by typing it from its start, so a title's parts stand beside it as words of
// their own. Written by the model (2026-12-30), not read by a Chinese speaker.

import Foundation

extension SettingsSearchSynonyms {
    /// Chinese synonyms keyed by the entry's frozen English `title`.
    nonisolated static let chinese: [String: [String]] = [
        // Appearance
        "Dark mode": ["深色模式", "夜间模式", "深色", "浅色模式", "外观", "主题", "显示"],
        "Light mode background": ["浅色模式背景", "背景", "颜色", "浅色背景", "自定颜色", "主题色", "羊皮纸"],
        "Dark mode background": ["深色模式背景", "背景", "颜色", "深色背景", "自定颜色", "主题色"],
        "Companion feelings": ["伙伴的感受", "伙伴", "感受", "情绪", "心情", "饿", "渴", "睡觉", "就寝", "起床", "电子宠物"],
        "Home widgets": ["首页小组件", "小组件", "首页", "布局", "排列", "顺序", "排序"],
        // Goal & nutrition
        "Goal": ["目标", "减重", "减肥", "减脂", "保持", "增肌", "肌肉", "运动", "训练", "营养计划", "健美", "减量周"],
        "Sick mode": ["生病模式", "生病", "不舒服", "病假", "休息", "恢复", "康复"],
        "Show calories": ["显示热量", "热量", "千卡", "卡路里", "数字"],
        "Body & measurements": ["身体与围度", "身体", "身高", "体重", "年龄", "性别", "个人资料", "围度"],
        "Dietary preferences": ["饮食偏好", "饮食", "素食", "纯素", "过敏", "忌口", "无麸质", "清真", "乳糖"],
        "Nutrition targets": ["营养目标", "营养", "蛋白质", "碳水", "脂肪", "宏量营养素", "目标值"],
        "Calorie deficit": ["热量缺口", "缺口", "减脂", "减重", "热量"],
        // Reminders, water, care
        "Daily check-in reminder": ["每日打卡提醒", "打卡", "提醒", "每日提醒"],
        "Notifications": ["通知", "提醒", "推送", "消息", "横幅"],
        "Reminder time": ["提醒时间", "时间", "几点", "提醒"],
        "Gentle reminders": ["温和提醒", "提醒", "轻推", "温和"],
        "Water bottle size": ["水瓶容量", "水瓶", "水杯", "容量", "毫升", "盎司"],
        "Daily water target": ["每日饮水目标", "饮水", "喝水", "水", "目标", "补水"],
        "Personal care tasks": ["个人关怀任务", "关怀", "自我关怀", "任务", "习惯", "护肤", "刷牙"],
        "Quick log shortcuts": ["快速记录快捷方式", "快速记录", "快捷", "快捷方式"],
        // Sounds & haptics
        "Sounds & haptics": ["声音与触感", "声音", "触感", "振动", "震动", "音效", "静音"],
        "Haptics": ["触感", "振动", "震动", "触感反馈"],
        "Game sounds": ["游戏音效", "音效", "声音", "游戏"],
        "Workout haptics": ["训练触感", "训练", "振动", "震动", "触感"],
        "Workout sounds": ["训练声音", "训练", "声音", "提示音"],
        "Spoken cues": ["语音提示", "语音", "朗读", "播报", "口令"],
        "Cooking timer sound": ["烹饪计时器声音", "计时器", "烹饪", "闹铃", "声音"],
        "Breathing haptics": ["呼吸触感", "呼吸", "振动", "震动", "触感"],
        // Home map (World build step 5c)
        "Home map": ["首页地图", "地图", "首页", "世界"],
        "Map the world in the background": ["在后台绘制世界地图", "后台", "位置", "定位", "地图", "跟踪"],
        "Uncover the map as you go": ["边走边探索地图", "迷雾", "探索", "地图", "揭开"],
        "Save new routes": ["保存新路线", "路线", "保存", "小路", "轨迹"],
        "Show worn paths": ["显示足迹小路", "足迹", "小路", "路径", "常走"],
        "Live planes nearby": ["附近的实时航班", "飞机", "航班", "实时", "附近"],
        "Download maps": ["下载地图", "下载", "离线地图", "地图", "离线"],
        "Tracker diary": ["追踪日志", "追踪", "日志", "记录", "跟踪"],
        "Log my bike rides": ["记录我的骑行", "骑行", "自行车", "单车", "骑车"],
        "Remember places I stop at": ["记住我停留的地点", "地点", "停留", "常去", "位置"],
        "Remember places I eat out": ["记住我外出就餐的地点", "餐厅", "外出就餐", "下馆子", "饭店"],
        "Homes and hotels": ["住所与酒店", "家", "住所", "酒店", "宾馆", "住宿"],
        "Delete map history": ["删除地图历史", "删除", "地图", "历史", "清除"],
        // AI & data sources
        "AI status": ["AI 状态", "AI", "人工智能", "智能", "模型", "状态"],
        "Turn AI off": ["关闭 AI", "AI", "人工智能", "关闭", "停用"],
        "Web nutrition lookup": ["网络营养查询", "营养", "网络", "查询", "搜索", "联网"],
        "Packaged foods": ["包装食品", "包装", "食品", "条形码", "扫码", "品牌"],
        "Weather-aware recovery prompts": ["结合天气的恢复提示", "天气", "恢复", "提示", "气温"],
        "Notice body tension": ["留意身体紧张", "紧张", "身体", "压力", "放松"],
        // Health
        "Health access": ["健康访问权限", "健康", "权限", "访问", "苹果健康"],
        "Cycle & period access": ["周期与经期访问权限", "周期", "经期", "月经", "健康", "权限"],
        "Intimate logging access": ["亲密记录访问权限", "亲密", "性行为", "健康", "权限"],
        "Activity & steps access": ["活动与步数访问权限", "活动", "步数", "走路", "健康", "权限"],
        "Workout access": ["训练访问权限", "训练", "体能训练", "健身", "健康", "权限"],
        "Mindfulness access": ["正念访问权限", "正念", "冥想", "呼吸", "健康", "权限"],
        "Body vitals access": ["身体指标访问权限", "心率", "体征", "睡眠", "体重", "健康", "权限"],
        "Health integration": ["健康整合", "健康", "同步", "整合", "连接"],
        "Open Health Privacy Settings": ["打开健康隐私设置", "健康", "隐私", "设置", "权限"],
        // Memory & signals
        "Core memory": ["核心记忆", "记忆", "记住", "回忆"],
        "Forget a memory": ["忘记一条记忆", "忘记", "删除记忆", "记忆", "遗忘"],
        "Signals": ["信号", "规律", "数据", "洞察"],
        "Proximity debug tools": ["附近功能调试工具", "调试", "附近", "蓝牙"],
        "Tier 2 memory": ["第二层记忆", "记忆", "第二层", "长期记忆"],
        "Derived signals": ["推导信号", "信号", "推导", "规律"],
        "Connection Inspector": ["连接检查器", "连接", "检查", "调试"],
        "Connection History": ["连接历史", "连接", "历史", "记录"],
        // Privacy & data
        "Connect by tapping phones": ["碰一碰手机来连接", "碰一碰", "连接", "好友", "靠近", "手机"],
        "Sync to iCloud": ["同步到 iCloud", "iCloud", "同步", "云", "备份"],
        "Delete iCloud data": ["删除 iCloud 数据", "iCloud", "删除", "云", "数据"],
        "Sealed backup for journal entries": ["日记的密封备份", "密封备份", "日记", "备份", "加密"],
        "Sealed backup for period data": ["经期数据的密封备份", "密封备份", "经期", "备份", "加密"],
        "Airports and flights": ["机场与航班", "机场", "航班", "飞机", "飞行", "旅行"],
        "Flights from Calendar": ["来自日历的航班", "日历", "航班", "行程"],
        "Add past flights": ["添加过去的航班", "航班", "添加", "过去", "历史"],
        "Multiple devices": ["多台设备", "设备", "多设备", "iPad", "第二台"],
        "Encrypted backup status": ["加密备份状态", "加密", "备份", "状态"],
        "Include local data in iOS backup": ["在 iOS 备份中包含本机数据", "备份", "iOS", "本机", "本地"],
        "Export my data": ["导出我的数据", "导出", "数据", "下载", "拷贝"],
        "Share with a trainer": ["与教练分享", "教练", "分享", "私教", "摘要"],
        "Manual plan exchange": ["手动交换计划", "计划", "交换", "手动", "导入"],
        "Also include in trainer summaries": ["同时包含在教练摘要中", "教练", "摘要", "包含"],
        "Recipes you share": ["你分享的食谱", "食谱", "分享", "共享"],
        "Delete everything": ["全部删除", "删除", "清除", "抹掉", "重置", "注销"],
        "AI activity log": ["AI 活动记录", "AI", "活动", "记录", "日志"],
        "Privacy Policy": ["隐私政策", "隐私", "政策", "条款"],
        "Acknowledgments": ["致谢", "许可", "开源", "版权"],
        "Safety & reporting": ["安全与举报", "安全", "举报", "投诉", "求助"],
        // App lock
        "App lock": ["应用锁", "密码", "锁", "锁定", "解锁"],
        "Set up app lock": ["设置应用锁", "应用锁", "密码", "设置"],
        "Passcode type": ["密码类型", "密码", "类型", "数字", "字母"],
        "Change passcode": ["更改密码", "密码", "更改", "修改"],
        "Lock now": ["立即锁定", "锁定", "上锁", "立即"],
        "Turn off passcode": ["关闭密码", "密码", "关闭", "停用"],
        "Face ID / Touch ID": ["面容 ID", "触控 ID", "面容", "指纹", "人脸"],
        "Reset app lock": ["重置应用锁", "重置", "应用锁", "忘记密码"],
        // Friends & sharing
        "Nearby friends": ["附近的好友", "附近", "好友", "朋友", "蓝牙"],
        "Nearby check": ["附近功能检查", "附近", "检查", "诊断"],
        "Friends & Blocks": ["好友与屏蔽", "好友", "屏蔽", "拉黑", "朋友"],
        "Change name": ["更改名字", "名字", "昵称", "改名", "姓名"],
        // Household (step 2c): the owner's word for it is "hogar".
        "Household": ["家庭", "家人", "同住", "室友", "共享"],
        "Catch up in person": ["当面同步", "同步", "当面", "见面"],
        "Your coach": ["你的教练", "教练", "私教"],
        "Connect to a coach": ["连接教练", "教练", "连接", "配对", "编号"],
        "Share your vibe": ["分享你的心情", "心情", "分享", "状态"],
        "Nearby hearts": ["附近的爱心", "爱心", "附近", "金色爱心"],
        "Deliver hearts when apart": ["不在一起时送达爱心", "爱心", "送达", "远程"],
        "Nearby recipe shares": ["附近的食谱分享", "食谱", "附近", "分享"],
        "Show my name to everyone": ["向所有人显示我的名字", "名字", "显示", "所有人", "公开"],
        "Clothing shops with friends": ["与好友的服装商店", "商店", "服装", "衣橱", "好友"],
        // Period-sensitive
        "Period tracking": ["经期跟踪", "经期", "月经", "周期", "例假", "大姨妈"],
        "Intimacy tracking": ["亲密记录", "亲密", "性行为", "性生活"],
        "Advanced period tracking": ["高级经期跟踪", "经期", "高级", "排卵", "易孕期", "宫颈黏液"]
    ]
}
