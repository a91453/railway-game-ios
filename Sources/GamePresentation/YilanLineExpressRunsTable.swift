// Written by tools/real-timetables/extract_yilan_runs.py (decision 1127); do not edit by hand.
// YilanLineExpressRunsTests checks it against tra_branch_runs.json.

extension YilanLineExpressRuns {
    /// Each limited express of the Yilan Line's timetable: its first
    /// departure and last arrival, seconds of the day, the weekdays it
    /// runs (bit 0 Sunday), and what the timetable says it runs as
    /// (its `carName`).
    static let runs: [Run] = [
        Run(start: 23070, end: 26959, days: 0b1111111, model: "自強(普,障)"), // 402
        Run(start: 24177, end: 28104, days: 0b1111111, model: "自強(普,障)"), // 203
        Run(start: 25003, end: 29186, days: 0b1111111, model: "自強(3000障)"), // 406
        Run(start: 26717, end: 30603, days: 0b1111111, model: "自強(普,障)"), // 401
        Run(start: 28654, end: 34740, days: 0b1111111, model: "自強(PP障)"), // 272
        Run(start: 29853, end: 34046, days: 0b1111111, model: "自強(3000親障)"), // 410
        Run(start: 30302, end: 34710, days: 0b1111111, model: "自強(3000障)"), // 207
        Run(start: 31588, end: 35974, days: 0b1100001, model: "自強(3000障)"), // 405
        Run(start: 32580, end: 37583, days: 0b1111111, model: "自強(D31)"), // 209
        Run(start: 32863, end: 36986, days: 0b1111111, model: "自強(3000障)"), // 472
        Run(start: 34519, end: 39090, days: 0b1000001, model: "自強(3000親障)"), // 214
        Run(start: 35193, end: 39446, days: 0b0000001, model: "自強(普,障)"), // 416
        Run(start: 35193, end: 39446, days: 0b1000010, model: "自強(3000親障)"), // 418
        Run(start: 35474, end: 39786, days: 0b1111111, model: "自強(3000障)"), // 407
        Run(start: 35685, end: 39992, days: 0b1111111, model: "自強(3000障)"), // 278
        Run(start: 36583, end: 40772, days: 0b1111111, model: "自強(3000障)"), // 280
        Run(start: 37557, end: 42578, days: 0b1111111, model: "自強(PP障12)"), // 270
        Run(start: 38788, end: 43170, days: 0b1111111, model: "自強(3000障)"), // 411
        Run(start: 39360, end: 43826, days: 0b1111111, model: "自強(3000障)"), // 422
        Run(start: 40148, end: 44243, days: 0b1111111, model: "自強(普,障)"), // 271
        Run(start: 40485, end: 44426, days: 0b1111111, model: "自強(太,障)"), // 218
        Run(start: 40890, end: 45573, days: 0b1100001, model: "自強(3000障)"), // 213
        Run(start: 42728, end: 46690, days: 0b1111111, model: "自強(太,障)"), // 217
        Run(start: 43015, end: 47119, days: 0b1111111, model: "自強(普,障)"), // 420
        Run(start: 44700, end: 49620, days: 0b1111111, model: "自強(普,障)"), // 224
        Run(start: 45508, end: 49852, days: 0b1111111, model: "自強(3000親障)"), // 415
        Run(start: 46441, end: 50657, days: 0b1000001, model: "自強(3000障)"), // 215
        Run(start: 47280, end: 51750, days: 0b1111111, model: "自強(普,障)"), // 219
        Run(start: 48900, end: 53370, days: 0b1111111, model: "自強(普,障)"), // 228
        Run(start: 49148, end: 53061, days: 0b1111111, model: "自強(普,障)"), // 417
        Run(start: 49560, end: 55140, days: 0b1111111, model: "自強(D31)"), // 221
        Run(start: 51282, end: 55657, days: 0b1111111, model: "自強(3000障)"), // 428
        Run(start: 52537, end: 56699, days: 0b1100001, model: "自強(3000障)"), // 232
        Run(start: 53068, end: 57472, days: 0b1111111, model: "自強(3000障)"), // 419
        Run(start: 53250, end: 57206, days: 0b0000001, model: "自強(太,障)"), // 234
        Run(start: 54488, end: 58522, days: 0b1111111, model: "自強(普,障)"), // 273
        Run(start: 55543, end: 59726, days: 0b1111111, model: "自強(3000障)"), // 432
        Run(start: 55700, end: 61472, days: 0b1111111, model: "自強(PP障12)"), // 277
        Run(start: 57879, end: 61826, days: 0b0100001, model: "自強(普,障)"), // 236
        Run(start: 58588, end: 62886, days: 0b1111111, model: "自強(3000障)"), // 423
        Run(start: 59083, end: 63326, days: 0b1111111, model: "自強(3000障)"), // 434
        Run(start: 59520, end: 65070, days: 0b1111111, model: "自強(D31)"), // 238
        Run(start: 59940, end: 66848, days: 0b1111111, model: "莒光"), // 653
        Run(start: 60988, end: 65235, days: 0b1111111, model: "自強(3000障)"), // 477
        Run(start: 62640, end: 68192, days: 0b0100000, model: "自強(PP障)"), // 281
        Run(start: 62640, end: 68192, days: 0b1011111, model: "自強(PP障)"), // 281
        Run(start: 63076, end: 67710, days: 0b1111111, model: "自強(3000障)"), // 442
        Run(start: 63308, end: 67369, days: 0b1111111, model: "自強(太,障)"), // 231
        Run(start: 64957, end: 68906, days: 0b1111111, model: "自強(普,障)"), // 282
        Run(start: 65668, end: 69857, days: 0b1111111, model: "自強(3000障)"), // 431
        Run(start: 65968, end: 70140, days: 0b0100001, model: "自強(3000親障)"), // 427
        Run(start: 65968, end: 70140, days: 0b1000000, model: "自強(普,障)"), // 425
        Run(start: 66520, end: 67140, days: 0b1111111, model: "自強(PP障)"), // 176
        Run(start: 66868, end: 71292, days: 0b1111111, model: "自強(3000障)"), // 283
        Run(start: 67928, end: 71939, days: 0b0000001, model: "自強(太,障)"), // 233
        Run(start: 67933, end: 71910, days: 0b1111111, model: "自強(3000障)"), // 438
        Run(start: 68788, end: 72975, days: 0b1111111, model: "自強(3000障)"), // 285
        Run(start: 68850, end: 74641, days: 0b1111111, model: "自強(D31)"), // 246
        Run(start: 70243, end: 74432, days: 0b0100001, model: "自強(3000障)"), // 250
        Run(start: 70320, end: 74850, days: 0b1111111, model: "自強(普,障)"), // 235
        Run(start: 71205, end: 75146, days: 0b1111111, model: "自強(太,障)"), // 248
        Run(start: 71848, end: 76294, days: 0b1111111, model: "自強(3000親障)"), // 439
        Run(start: 73545, end: 77479, days: 0b1111111, model: "自強(普,障)"), // 448
        Run(start: 73857, end: 77890, days: 0b0100001, model: "自強(普,障)"), // 237
        Run(start: 75960, end: 80257, days: 0b1111111, model: "自強(3000障)"), // 252
        Run(start: 77414, end: 81780, days: 0b1111111, model: "自強(3000親障)"), // 445
        Run(start: 78157, end: 82106, days: 0b1111111, model: "自強(普,障)"), // 288
        Run(start: 78466, end: 84660, days: 0b1111111, model: "莒光"), // 554
        Run(start: 80581, end: 84806, days: 0b1111111, model: "自強(普,障)"), // 256
        Run(start: 81788, end: 85764, days: 0b1111111, model: "自強(普,障)"), // 447
        Run(start: 89488, end: 93997, days: 0b0100000, model: "自強(普,障)"), // 452
    ]
}
