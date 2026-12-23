import type { Metadata } from "next";

// Static page (no server/db imports) so it works in both the hosted web
// build and the Capacitor static export. Its public URL is required by
// Google Play's data-safety/privacy-policy declaration.
export const metadata: Metadata = {
  title: "حریم خصوصی | حکم سرا",
  description: "سیاست حریم خصوصی بازی حکم سرا",
};

const sections: [string, string[]][] = [
  [
    "۱. چه داده‌هایی جمع‌آوری می‌شود؟",
    [
      "حساب کاربری به‌صورت مهمان روی دستگاه شما ساخته می‌شود: یک نام کاربری (که خودتان انتخاب می‌کنید)، یک آواتار و یک شناسه عددی عمومی.",
      "اگر ایمیل خود را در تنظیمات متصل کنید، ایمیل شما فقط برای ورود و بازیابی حساب ذخیره می‌شود.",
      "پیشرفت بازی (سکه، امتیاز تجربه، سطح، آیتم‌های فروشگاه، نتایج بازی‌ها و دوستان) روی سرور بازی ذخیره می‌شود تا روی همه دستگاه‌ها در دسترس باشد.",
      "در نسخه اندروید، تبلیغات بنری و تبلیغات جایزه‌ای اختیاری (با دیدن تبلیغ سکه دریافت می‌کنید) از طریق شبکه تبلیغاتی تپسل نمایش داده می‌شود؛ این شبکه برای نمایش و اندازه‌گیری تبلیغات از شناسه تبلیغاتی دستگاه و اطلاعات فنی مانند مدل دستگاه و نوع اتصال استفاده می‌کند. پرداخت واقعی هم در حال حاضر فعال نیست.",
    ],
  ],
  [
    "۲. این داده‌ها کجا و چرا استفاده می‌شوند؟",
    [
      "داده‌ها فقط برای اجرای بازی استفاده می‌شوند: ساخت حساب، بازی آنلاین و آفلاین، ذخیره سکه و آیتم‌ها، جدول رتبه‌بندی، دوستان و اعلان‌های داخل بازی.",
      "نام کاربری و آواتار شما در بازی برای بازیکنان دیگر نمایش داده می‌شود (هم‌تیمی‌ها، حریفان، جدول رتبه‌بندی و پروفایل عمومی). ایمیل شما هرگز نمایش داده نمی‌شود.",
    ],
  ],
  [
    "۳. اشتراک‌گذاری داده",
    [
      "داده‌های شما به هیچ شخص یا شرکت ثالثی فروخته یا اجاره داده نمی‌شود. داده‌های حساب و بازی روی سرور بازی (ارائه‌دهنده میزبانی) ذخیره می‌شوند؛ شناسه تبلیغاتی و داده‌های فنی لازم برای نمایش تبلیغ به شبکه تبلیغاتی تپسل ارسال می‌شود.",
    ],
  ],
  [
    "۴. امنیت و نگهداری",
    [
      "رمز عبور حساب‌های متصل به ایمیل به‌صورت هش‌شده ذخیره می‌شود و نشست ورود با توکن امن مدیریت می‌شود. اتصال برنامه به سرور با HTTPS انجام می‌شود.",
      "حساب مهمان با یک توکن روی دستگاه شما نگه داشته می‌شود؛ اگر دستگاه را عوض کنید و ایمیل متصل نکرده باشید، حساب قابل بازیابی نیست.",
    ],
  ],
  [
    "۵. حذف حساب و داده‌ها",
    [
      "برای حذف حساب و همه داده‌های مرتبط، از داخل بازی به تنظیمات بروید یا از طریق صفحه بازی در مارکت‌ها با ما در تماس باشید؛ پس از تأیید هویت، داده‌ها حذف می‌شوند.",
    ],
  ],
  [
    "۶. کودکان",
    [
      "این بازی برای عموم طراحی شده و هیچ محتوای نامناسب یا چت آزاد ندارد. پیام‌های سریع داخل بازی محدود به عبارت‌های آماده بازی است.",
    ],
  ],
];

export default function PrivacyPage() {
  return (
    <main
      dir="rtl"
      lang="fa"
      style={{
        maxWidth: 760,
        margin: "0 auto",
        padding: "32px 20px 64px",
        lineHeight: 2,
        color: "#f4efe0",
      }}
    >
      <h1 style={{ fontSize: 28, color: "#ecbf62", marginBottom: 8 }}>
        سیاست حریم خصوصی حکم سرا
      </h1>
      <p style={{ opacity: 0.8 }}>
        آخرین به‌روزرسانی: آذر ۱۴۰۵ — این صفحه به زبان فارسی است و خلاصه
        شرایط انگلیسی آن نیز دربرگیرنده همین موارد است.
      </p>
      {sections.map(([title, body]) => (
        <section key={title}>
          <h2 style={{ fontSize: 19, color: "#ecbf62", marginTop: 28 }}>{title}</h2>
          {body.map((p) => (
            <p key={p.slice(0, 24)} style={{ opacity: 0.92 }}>
              {p}
            </p>
          ))}
        </section>
      ))}
      <section>
        <h2 style={{ fontSize: 19, color: "#ecbf62", marginTop: 28 }}>
          ۷. درباره این بازی (English summary)
        </h2>
        <p dir="ltr" lang="en" style={{ opacity: 0.92, textAlign: "left" }}>
          Hokm Sara stores a guest account (username, avatar, public numeric
          ID), optional e-mail for account linking, and game progress (coins,
          XP, level, inventory, match results, friends) on its game server
          solely to run the game. Data is never sold or shared with third
          parties; the Android app shows banner and optional rewarded ads via
          the Tapsell ad network, which uses the device advertising ID and
          basic device/connection data to serve and measure ads, and
          real-money payments are not enabled. Contact us via the store
          listing to request account/data deletion.
        </p>
      </section>
    </main>
  );
}
