"use client";
import { createContext, useContext } from "react";

export type Lang = "fa" | "en";
type Dict = Record<string, string>;

const en: Dict = {
  appName: "Hokm Sara", loadTip1: "Brewing the tea…", loadTip2: "Shuffling the cards…", loadTip3: "Setting up the table…", playOnline: "Online Game", playOnlineSub: "Play against real players", playOffline: "Offline Game", playOfflineSub: "Play against the computer",
  connecting: "Connecting to server…", checkingVersion: "Checking version…", readyMsg: "Ready",
  noInternetTitle: "No internet connection", noInternetBody: "You can still enjoy Offline Mode against the AI.",
  exitGame: "Exit Game", enterOffline: "Enter Offline Mode", exitHint: "You can close the app from your device.",
  updateTitle: "Update required", updateBody: "A newer version of Hokm Sara is required to play online.", update: "Update",
  chooseName: "Choose your name", chooseAvatar: "Choose your avatar", username: "Username", start: "Start playing",
  guestNote: "A guest account is created on this device. Link an e-mail in Settings to keep your progress if you change phones — without linking, a lost device cannot be recovered.",
  nameTaken: "This username is taken", name_length: "3 to 16 characters", name_chars: "Letters, digits and _ only", name_offensive: "This name is not allowed",
  name_invalid: "Invalid name", available: "Available", bad_input: "Invalid input",
  online: "Online", offline: "Offline", store: "Store", friends: "Friends", leaderboard: "Leaderboards", settings: "Settings", notifications: "Notifications",
  home: "Home", back: "Back", close: "Close", cancel: "Cancel", confirm: "Confirm", copy: "Copy", copied: "Copied", save: "Save", loading: "Loading…",
  level: "Level", coins: "coins", xp: "XP", id: "ID", wins: "Wins", winPct: "Win %", matches: "Matches",
  onlineTables: "Online tables", hands: "{n} hands", entryFee: "Entry fee", prize: "Winners get {n} each",
  league_3: "Ghahvechi", league_5: "Louti", league_7: "Pahlevoon",
  winTarget: "Win target: {n} hands", startWithFee: "Start with {n}",
  playWithFriends: "Play with friends (Create lobby)", startFree: "Start game (Free)",
  quickMatch: "Quick match", createLobby: "Play with friends", insufficient: "Not enough coins", activeMatch: "You have a match in progress",
  rejoin: "Rejoin", searching: "Searching for players…", fillAI: "Empty seats are filled by matchmaking",
  lobby: "Lobby", seat: "Seat", team: "Team", ready: "Ready", notReady: "Not ready", host: "Host", invite: "Invite", inviteById: "Invite a friend",
  leaveLobby: "Leave lobby", startMatch: "Start match", empty: "Empty seat", yourTeam: "Your team", theirTeam: "Opponents", waitingPlayers: "Waiting for players",
  offlineMode: "Offline Mode", offlineSub: "Practice against 3 AI opponents. Fee: {fee} coins. No XP or coin rewards.",
  difficulty: "Difficulty", easy: "Easy", medium: "Medium", hard: "Hard", matchLength: "Match length", startOffline: "Start ({fee} coins)",
  you: "You", partner: "Partner", ai: "AI", hakem: "Hakem", trump: "Trump", chooseTrump: "Choose the trump suit", hakemChoosing: "{name} is choosing trump…",
  dealing: "Dealing for Hakem…", hakemIs: "{name} is the Hakem", yourTurn: "Your turn", tricks: "Tricks", handsLabel: "Hands", toWin: "first to {n}",
  handWon: "Hand {n}: {team} won {a}–{b}", us: "Us", them: "Them", hakemStays: "Hakem stays", hakemPasses: "Hakem passes to the right",
  leaveMatch: "Leave match", leaveTitle: "Leave this match?", leaveBodyOnline: "Leaving loses your entry fee and may temporarily restrict you from online matches.",
  leaveBodyOffline: "The offline entry fee will not be refunded.", continuePlaying: "Continue playing", leave: "Leave match",
  aiControl: "AI is playing for you", takeBack: "Take back control", quickChat: "Quick chat",
  victory: "Victory!", defeat: "Defeat", finalScore: "Final score", reward: "Reward", practiceNote: "Practice match — no coins or XP awarded.",
  levelUp: "Level up!", finalizing: "Confirming result with server…", backHome: "Back to home", watchAd: "Watch ad: +{n} coins",
  adLoading: "Ad playing… {s}s", adDone: "+{n} coins!", adUnavailable: "No ad is available right now", noAd: "No ad is available right now",
  adNeedsServer: "Reward will be credited after server verification",
  coinPacks: "Coin packs", items: "Items", collection: "My Collection", loadout: "Current loadout", loadoutHint: "How you look in the game", locked: "Locked", loadoutUpdated: "Loadout updated", badgeSlots: "You can wear up to 3 badges.", collectionNote: "Locked items unlock once you buy or earn them in the store, daily rewards or bundles.", bundles: "Premium bundles", avatars: "Avatars", frames: "Frames", cardBacks: "Card backs", badges: "Badges", tables: "Tables",
  buy: "Buy", owned: "Owned", equip: "Equip", unequip: "Unequip", equipped: "Equipped", preview: "Preview", exclusive: "Exclusive to bundle", reward_only: "Reward item",
  paymentsOff: "Real-money purchases are not active yet", price: "Price", toman: "Toman", undiscounted: "Regular price", off: "{n}% off", includes: "Includes",
  friendId: "Friend's numeric ID", addFriend: "Add friend", sendRequest: "Send request", requests: "Requests", sent: "Sent", noFriends: "No friends yet — add one by their numeric ID.",
  accept: "Accept", reject: "Reject", cancelRequest: "Cancel", remove: "Remove friend", onlineNow: "Online", offlineNow: "Offline", inMatch: "In match",
  friendSent: "Request sent", pending: "Pending", relation_friend: "Friends", profile: "Profile", report: "Report", reportTitle: "Report player",
  reportCheating: "Cheating or game manipulation", reportMalicious: "Malicious behavior / ruining the match", reportUsername: "Inappropriate username", reportBug: "Exploiting a bug", reportOther: "Other",
  reportNote: "Optional short explanation", reportSent: "Report sent to moderators",
  wealth: "Wealthiest", mostWins: "Most wins", winRate: "Win rate", daily: "Daily", weekly: "Weekly", lifetime: "Lifetime", yourRank: "Your rank", minMatches: "Requires at least {n} online matches",
  noEntries: "No entries yet", rewardsInfo: "Top 3 earn rewards. Periods follow Tehran time.",
  language: "Language", sound: "Sound effects", music: "Music", volume: "Volume", notifPrefs: "Notification categories", account: "Account", changeName: "Change username",
  freeChange: "Free change available", paidChange: "Costs {n} coins", nextFree: "Next free change: {d}", linkAccount: "Link e-mail account", email: "E-mail", password: "Password (8+ chars)",
  linked: "Account linked", logoutNote: "Linking protects your account if you lose this device.",
  cat_friend_request: "Friend requests", cat_friend_online: "Friends coming online", cat_invite: "Game invitations", cat_result: "Match results & rewards", cat_leaderboard: "Leaderboard rewards", cat_announcement: "Announcements",
  n_friend_request: "{username} sent you a friend request", n_friend_online: "{username} is online", n_invite: "{from} invited you to a {length}-hand table", n_result: "Match finished: {res}",
  n_leaderboard: "Leaderboard reward ({period}): rank {rank}", n_system: "Notice from moderators", n_announcement: "Announcement", won: "won", lost: "lost", noNotifs: "No notifications",
  markAll: "Mark all read", join: "Join",
  dailyTitle: "Daily reward", dailyDay: "Day {n}", claim: "Claim", claimed: "Claimed!", dayItem: "+ exclusive frame",
  restricted: "Online play restricted until {d}", maintenance: "Server is under maintenance", suspended: "This account is suspended or banned.",
  errors: "Something went wrong", insufficient_coins: "Not enough coins", online_restricted: "You are temporarily restricted from online matches", in_match: "You are already in a match",
  in_lobby: "You are already in a lobby", rate_limited: "Too many requests, slow down", conflict: "Conflict, try again", already_claimed: "Already claimed today", ad_daily_limit: "Daily ad limit reached, try again tomorrow",
  update_required: "Please update the game", not_invited: "You were not invited", lobby_full: "Lobby is full", seat_taken: "Seat is taken", name_taken: "This username is taken",
  payments_disabled: "Payments are not active yet", already_owned: "Already owned", not_friends: "You can only invite friends", self: "That is your own ID", no_user: "Player not found",
  email_taken: "E-mail already used", bad_credentials: "Wrong e-mail or password", weak_password: "Password too short", bad_email: "Invalid e-mail",
  invited: "Invitation sent", paid: "Paid", ptsFor: "for", loginExisting: "I already have an account", login: "Log in", activeSeatsHint: "Pick a seat — opposite seats are teammates.",
  appVersion: "Version", version: "Version", exitConfirm: "Close the app using your device's back/home button.", tapToPlay: "Tap a highlighted card",
  announce: "Announcements", offlineNoAccount: "Offline mode needs a one-time online start to create your account.",
  logout: "Log out", dismiss: "Dismiss", wait: "Please wait…", pendingSync: "Offline fees will sync when you're online",
  rules: "Rules", rulesTitle: "How to play Hokm",
  rulesBody: "Four players sit in two teams: you and the player opposite you against the other two.\nThe Hakem is the first player to receive an Ace while cards are dealt one by one. The Hakem gets 5 cards and chooses the trump suit (Hokm); then everyone gets the rest, 13 cards each.\nThe Hakem leads the first trick. You must follow the suit that was led if you can. If you have none, you may play any card, including a trump.\nA trick is won by the highest trump, or the highest card of the led suit if no trump was played. The winner leads next.\nThe first team to win 7 tricks wins the hand. If the Hakem's team wins, the Hakem stays; otherwise the role passes to the player on the Hakem's right.\nA match is a set number of hands (3, 5 or 7): the team that wins the majority of them wins the match.",
  lowCoinsHint: "Not enough coins to play. Watch a short ad to get {n} coins.",
  history: "Match history", historyEmpty: "No finished online matches yet.", bestStreak: "Best win streak", netCoins: "Net coins (online)", leftMatch: "left early",
};

const fa: Dict = {
  appName: "حکم سرا", loadTip1: "چای داره دم می‌کشه…", loadTip2: "ورق‌ها دارن پخش می‌شن…", loadTip3: "میز داره آماده می‌شه…", playOnline: "بازی آنلاین", playOnlineSub: "با بازیکنان واقعی", playOffline: "بازی آفلاین", playOfflineSub: "مقابل هوش مصنوعی",
  connecting: "در حال اتصال به سرور…", checkingVersion: "بررسی نسخه…", readyMsg: "آماده",
  noInternetTitle: "اتصال اینترنت برقرار نیست", noInternetBody: "می‌توانید در حالت آفلاین با هوش مصنوعی بازی کنید.",
  exitGame: "خروج از بازی", enterOffline: "ورود به حالت آفلاین", exitHint: "برنامه را از دستگاه خود ببندید.",
  pressBackAgain: "برای خروج، دکمه برگشت را دوباره بزنید", backInMatchHint: "برای خروج از بازی از دکمه داخل بازی استفاده کنید",
  updateTitle: "به‌روزرسانی لازم است", updateBody: "برای بازی آنلاین باید نسخه جدید حکم سرا را نصب کنید.", update: "به‌روزرسانی",
  chooseName: "نام کاربری خود را انتخاب کنید", chooseAvatar: "آواتار خود را انتخاب کنید", username: "نام کاربری", start: "شروع بازی",
  guestNote: "یک حساب مهمان روی این دستگاه ساخته می‌شود. برای حفظ پیشرفت هنگام تعویض گوشی، در تنظیمات حساب ایمیلی را متصل کنید؛ بدون اتصال، با گم‌شدن دستگاه امکان بازیابی وجود ندارد.",
  nameTaken: "این نام کاربری گرفته شده است", name_length: "بین ۳ تا ۱۶ نویسه", name_chars: "فقط حروف، عدد و _", name_offensive: "این نام مجاز نیست",
  name_invalid: "نام نامعتبر", available: "قابل استفاده", bad_input: "ورودی نامعتبر",
  online: "آنلاین", offline: "آفلاین", store: "فروشگاه", friends: "دوستان", leaderboard: "رتبه‌بندی", settings: "تنظیمات", notifications: "اعلان‌ها",
  home: "خانه", back: "بازگشت", close: "بستن", cancel: "انصراف", confirm: "تأیید", copy: "کپی", copied: "کپی شد", save: "ذخیره", loading: "در حال بارگذاری…",
  level: "سطح", coins: "سکه", xp: "امتیاز تجربه", id: "شناسه", wins: "برد", winPct: "درصد برد", matches: "بازی",
  onlineTables: "میزهای آنلاین", hands: "{n} دست", entryFee: "ورودی", prize: "هر برنده {n} سکه می‌گیرد",
  league_3: "قهوه‌چی", league_5: "لوطی", league_7: "پهلوون",
  winTarget: "شرط برد: {n} دست", startWithFee: "شروع با {n}",
  playWithFriends: "بازی با دوستان (ساخت لابی)", startFree: "شروع بازی (رایگان)",
  quickMatch: "بازی سریع", createLobby: "بازی با دوستان", insufficient: "سکه کافی نیست", activeMatch: "یک بازی در جریان دارید",
  rejoin: "بازگشت به بازی", searching: "در جستجوی بازیکن…", fillAI: "صندلی‌های خالی توسط مچ‌میکینگ پر می‌شود",
  lobby: "لابی", seat: "صندلی", team: "تیم", ready: "آماده", notReady: "آماده نیست", host: "میزبان", invite: "دعوت", inviteById: "دعوت دوست",
  leaveLobby: "ترک لابی", startMatch: "شروع بازی", empty: "صندلی خالی", yourTeam: "تیم شما", theirTeam: "حریف", waitingPlayers: "در انتظار بازیکنان",
  offlineMode: "حالت آفلاین", offlineSub: "تمرین در برابر ۳ بازیکن هوش مصنوعی. هزینه: {fee} سکه. بدون سکه و امتیاز جایزه.",
  difficulty: "سختی", easy: "آسان", medium: "متوسط", hard: "سخت", matchLength: "طول بازی", startOffline: "شروع ({fee} سکه)",
  you: "شما", partner: "هم‌تیمی", ai: "هوش مصنوعی", hakem: "حاکم", trump: "حکم", chooseTrump: "خال حکم را انتخاب کنید", hakemChoosing: "{name} در حال انتخاب حکم است…",
  dealing: "پخش ورق برای تعیین حاکم…", hakemIs: "{name} حاکم شد", yourTurn: "نوبت شماست", tricks: "دست‌ها", handsLabel: "دست", toWin: "اولین به {n}",
  handWon: "دست {n}: {team} برد ({a}–{b})", us: "ما", them: "آن‌ها", hakemStays: "حاکم ثابت ماند", hakemPasses: "حکومت به نفر سمت راست رسید",
  leaveMatch: "ترک بازی", leaveTitle: "این بازی را ترک می‌کنید؟", leaveBodyOnline: "با ترک بازی، ورودی شما از دست می‌رود و ممکن است مدتی از بازی‌های آنلاین محروم شوید.",
  leaveBodyOffline: "هزینه ورودی بازی آفلاین بازگردانده نمی‌شود.", continuePlaying: "ادامه بازی", leave: "ترک بازی",
  aiControl: "هوش مصنوعی به جای شما بازی می‌کند", takeBack: "پس‌گرفتن کنترل", quickChat: "پیام سریع",
  victory: "پیروزی!", defeat: "شکست", finalScore: "نتیجه نهایی", reward: "جایزه", practiceNote: "بازی تمرینی — سکه یا امتیاز تجربه داده نمی‌شود.",
  levelUp: "ارتقای سطح!", finalizing: "در حال تأیید نتیجه با سرور…", backHome: "بازگشت به خانه", watchAd: "تماشای تبلیغ: +{n} سکه",
  adLoading: "تبلیغ در حال پخش… {s} ثانیه", adDone: "+{n} سکه!", adUnavailable: "فعلاً تبلیغی در دسترس نیست", noAd: "در حال حاضر تبلیغی برای نمایش وجود ندارد",
  adNeedsServer: "جایزه پس از تأیید سرور اضافه می‌شود",
  coinPacks: "بسته‌های سکه", items: "اقلام", collection: "کلکسیون من", loadout: "ترکیب فعلی", loadoutHint: "ظاهر تو در بازی", locked: "قفل", loadoutUpdated: "تجهیزات به‌روزرسانی شد", badgeSlots: "حداکثر ۳ نشان را هم‌زمان می‌توانی بپوشی.", collectionNote: "آیتم‌های قفل‌شده پس از خرید یا دریافت از فروشگاه، جوایز روزانه یا بسته‌ها باز می‌شوند.", bundles: "بسته‌های ویژه", avatars: "آواتارها", frames: "قاب‌ها", cardBacks: "پشت کارت", badges: "نشان‌ها", tables: "میزها",
  buy: "خرید", owned: "دارید", equip: "استفاده", unequip: "برداشتن", equipped: "در حال استفاده", preview: "پیش‌نمایش", exclusive: "ویژه بسته", reward_only: "جایزه‌ای",
  paymentsOff: "پرداخت واقعی هنوز فعال نشده است", price: "قیمت", toman: "تومان", undiscounted: "قیمت عادی", off: "{n}٪ تخفیف", includes: "شامل",
  friendId: "شناسه عددی دوست", addFriend: "افزودن دوست", sendRequest: "ارسال درخواست", requests: "درخواست‌ها", sent: "ارسال‌شده", noFriends: "هنوز دوستی ندارید — با شناسه عددی اضافه کنید.",
  accept: "پذیرش", reject: "رد", cancelRequest: "لغو", remove: "حذف دوست", onlineNow: "آنلاین", offlineNow: "آفلاین", inMatch: "در بازی",
  friendSent: "درخواست ارسال شد", pending: "در انتظار", relation_friend: "دوست", profile: "پروفایل", report: "گزارش", reportTitle: "گزارش بازیکن",
  reportCheating: "تقلب یا دستکاری بازی", reportMalicious: "رفتار مخرب / خراب‌کردن بازی", reportUsername: "نام کاربری نامناسب", reportBug: "سوءاستفاده از باگ", reportOther: "سایر",
  reportNote: "توضیح کوتاه (اختیاری)", reportSent: "گزارش برای ناظران ارسال شد",
  wealth: "ثروتمندترین‌ها", mostWins: "بیشترین برد", winRate: "درصد برد", daily: "روزانه", weekly: "هفتگی", lifetime: "تمام دوران", yourRank: "رتبه شما", minMatches: "حداقل {n} بازی آنلاین لازم است",
  noEntries: "هنوز موردی نیست", rewardsInfo: "سه نفر برتر جایزه می‌گیرند. دوره‌ها به وقت تهران است.",
  language: "زبان", sound: "افکت‌های صوتی", music: "موسیقی", volume: "میزان صدا", notifPrefs: "دسته‌بندی اعلان‌ها", account: "حساب کاربری", changeName: "تغییر نام کاربری",
  freeChange: "تغییر رایگان در دسترس است", paidChange: "هزینه: {n} سکه", nextFree: "تغییر رایگان بعدی: {d}", linkAccount: "اتصال حساب ایمیل", email: "ایمیل", password: "گذرواژه (حداقل ۸ نویسه)",
  linked: "حساب متصل شد", logoutNote: "اتصال حساب، در صورت گم‌شدن دستگاه از حساب شما محافظت می‌کند.",
  cat_friend_request: "درخواست دوستی", cat_friend_online: "آنلاین‌شدن دوستان", cat_invite: "دعوت به بازی", cat_result: "نتیجه و جایزه بازی", cat_leaderboard: "جایزه رتبه‌بندی", cat_announcement: "اطلاعیه‌ها",
  n_friend_request: "{username} برای شما درخواست دوستی فرستاد", n_friend_online: "{username} آنلاین شد", n_invite: "{from} گفت: «بیا یه بازی {length} امتیازی بزنیم!»", n_result: "بازی تمام شد: {res}",
  n_leaderboard: "جایزه رتبه‌بندی ({period}): رتبه {rank}", n_system: "پیام ناظران", n_announcement: "اطلاعیه", won: "بردید", lost: "باختید", noNotifs: "اعلانی وجود ندارد",
  markAll: "علامت‌گذاری همه", join: "پیوستن",
  dailyTitle: "جایزه روزانه", dailyDay: "روز {n}", claim: "دریافت", claimed: "دریافت شد!", dayItem: "+ قاب ویژه",
  restricted: "بازی آنلاین تا {d} محدود است", maintenance: "سرور در حال تعمیر است", suspended: "این حساب تعلیق یا مسدود شده است.",
  errors: "مشکلی پیش آمد", insufficient_coins: "سکه کافی نیست", online_restricted: "موقتاً از بازی آنلاین محروم هستید", in_match: "هم‌اکنون در یک بازی هستید",
  in_lobby: "هم‌اکنون در یک لابی هستید", rate_limited: "درخواست‌ها زیاد است، کمی صبر کنید", conflict: "تداخل رخ داد، دوباره تلاش کنید", already_claimed: "امروز دریافت کرده‌اید", ad_daily_limit: "سقف تبلیغ امروز تمام شد، فردا دوباره تلاش کنید",
  update_required: "لطفاً بازی را به‌روزرسانی کنید", not_invited: "دعوت نشده‌اید", lobby_full: "لابی پر است", seat_taken: "صندلی پر است", name_taken: "این نام کاربری گرفته شده است",
  payments_disabled: "پرداخت هنوز فعال نشده", already_owned: "قبلاً خریده‌اید", not_friends: "فقط دوستان را می‌توانید دعوت کنید", self: "این شناسه خودِ شماست", no_user: "بازیکن پیدا نشد",
  email_taken: "این ایمیل قبلاً استفاده شده", bad_credentials: "ایمیل یا گذرواژه اشتباه است", weak_password: "گذرواژه کوتاه است", bad_email: "ایمیل نامعتبر",
  invited: "دعوت ارسال شد", paid: "پولی", ptsFor: "برای", loginExisting: "قبلاً حساب دارم", login: "ورود", activeSeatsHint: "صندلی را انتخاب کنید — صندلی‌های روبه‌رو هم‌تیمی‌اند.",
  appVersion: "نسخه", version: "نسخه", exitConfirm: "برنامه را با دکمه بازگشت/خانه دستگاه ببندید.", tapToPlay: "روی یک کارت روشن بزنید",
  announce: "اطلاعیه‌ها", offlineNoAccount: "حالت آفلاین به یک‌بار ورود آنلاین برای ساخت حساب نیاز دارد.",
  logout: "خروج از حساب", dismiss: "بستن", wait: "کمی صبر کنید…", pendingSync: "هزینه‌های آفلاین پس از اتصال همگام می‌شود",
  rules: "قوانین", rulesTitle: "آموزش بازی حکم",
  rulesBody: "چهار بازیکن در دو تیم بازی می‌کنند: شما و بازیکن روبه‌رویتان در برابر دو بازیکن دیگر.\nحاکم اولین کسی است که هنگام پخش تک‌به‌تک کارت‌ها آس می‌گیرد. حاکم ۵ کارت می‌گیرد و خال حکم را انتخاب می‌کند؛ سپس بقیه کارت‌ها پخش می‌شود و هر نفر ۱۳ کارت دارد.\nحاکم دست اول را شروع می‌کند. اگر خال بازی‌شده را دارید، باید همان خال را بازی کنید. اگر ندارید، می‌توانید هر کارتی از جمله حکم بزنید.\nبرنده‌ی هر دست، بالاترین حکم است؛ اگر حکمی بازی نشده باشد، بالاترین کارتِ همان خالِ شروع. برنده دست بعد را شروع می‌کند.\nتیمی که اول به ۷ دست برسد، آن دور را می‌برد. اگر تیم حاکم ببرد، حاکم همان می‌ماند؛ در غیر این صورت حاکمیت به بازیکن سمت راست حاکم می‌رسد.\nیک بازی چند دور دارد (۳، ۵ یا ۷ دور) و تیمی که اکثریت دورها را ببرد، برنده‌ی بازی است.",
  lowCoinsHint: "سکه‌ی کافی برای بازی نداری. با دیدن یک تبلیغ کوتاه {n} سکه بگیر.",
  history: "تاریخچه‌ی بازی‌ها", historyEmpty: "هنوز بازی آنلاینی تمام نشده است.", bestStreak: "بیشترین برد پیاپی", netCoins: "سود و زیان سکه (آنلاین)", leftMatch: "ترک زودهنگام",
};

export const DICTS: Record<Lang, Dict> = { en, fa };

export interface I18n {
  lang: Lang;
  t: (key: string, vars?: Record<string, string | number>) => string;
  n: (v: number) => string;
  date: (iso: string | number | Date) => string;
  setLang: (l: Lang) => void;
  rtl: boolean;
}
export const I18nCtx = createContext<I18n>(null as unknown as I18n);
export const useI18n = () => useContext(I18nCtx);

export function makeI18n(lang: Lang, setLang: (l: Lang) => void): I18n {
  const d = DICTS[lang];
  const locale = lang === "fa" ? "fa-IR" : "en-US";
  const nf = new Intl.NumberFormat(locale);
  return {
    lang,
    rtl: lang === "fa",
    setLang,
    t: (key, vars) => {
      let s = d[key] ?? en[key] ?? key;
      if (vars) for (const [k, v] of Object.entries(vars)) s = s.replace(`{${k}}`, typeof v === "number" ? nf.format(v) : String(v));
      return s;
    },
    n: (v) => nf.format(v),
    date: (x) =>
      new Intl.DateTimeFormat(lang === "fa" ? "fa-IR" : "en-GB", { timeZone: "Asia/Tehran", dateStyle: "medium", timeStyle: "short" }).format(new Date(x)),
  };
}
