# Privacy Policy — Quran Pen (قلم القرآن)

**Last updated:** 14 December 2026

Quran Pen ("the app") is a Quran reader for Android that lets you write, highlight and draw on the pages of the Madinah Mushaf. This policy explains what information the app uses and what it does not.

**Contact:** [YOUR EMAIL ADDRESS]

## 1. Summary

- The app works fully **without an account and without an internet connection**.
- Your notes, drawings, bookmarks, reading goal and settings are stored **only on your device**.
- If you choose to sign in, your **last read page** is also stored in the cloud so you can continue on your other devices. Only you can read it.
- If you also use the optional **Reading Friends** feature, a small reading summary is stored in the cloud and shared only with friends you accept.
- We do not show ads, do not sell data, and do not use analytics or tracking.

## 2. Information stored on your device only

The following never leaves your device:

- Your handwritten annotations, highlights and drawings
- Bookmarks
- Your daily reading goal and reading progress
- App settings (theme, pen options, page layout)

Your last read page is also kept on your device, and leaves it only if you sign in (see below).

Uninstalling the app deletes this data.

Daily reminders and streak warnings, if you turn them on, are created on your device and send nothing anywhere.

## 3. Optional account: page sync and Reading Friends

Signing in is optional. You can sign in with Google or with an email address and password. The app then uses Google Firebase (Firebase Authentication and Cloud Firestore).

**Page sync** is on while you are signed in. It stores your account identifier, your last read page number and the time you reached it, so that your other devices signed in to the same account can continue from there. Only you can read it. Signing out stops syncing from that device.

If you also turn on **Reading Friends**, the app stores:

- Your account identifier, and the display name you choose (up to 40 characters)
- Your personal invite code
- A daily summary: the number of Mushaf pages read today, your daily goal and your reading streaks
- Friend requests and friendships between you and other users
- Reminders ("nudges") and shared reading challenges you send or receive

**Friend notifications** are off until you turn them on. The app then stores, for each of your devices, an address for notifications (a Firebase Cloud Messaging token), which notifications you chose, your quiet hours and your time zone offset. When you meet your goal or send a reminder, the app tells our notification server (running on Cloudflare Workers), sending your sign-in token, which identifies your account and may include your email address. The server checks it, reads what it needs from Firestore, sends the notifications through Firebase Cloud Messaging, and keeps the names of the friends it already told you about, so that you are not told twice. Friends who accepted you may be notified when you meet your daily goal (only while you share your summary) or when you send them a reminder. Turning these notifications off or signing out removes the device's address.

This summary is visible only to friends whose request you have accepted. It does **not** include your notes, drawings, bookmarks, your last read page, or which pages you read. Other users cannot see your email address.

Google Sign-In provides us with your account identifier and may provide your email address and name to the app; we use them only to sign you in. If you sign in with email, Firebase Authentication stores your email address and handles your password; the app does not store the password.

## 4. Deleting your data

You can delete your account from the account screen in the app. This removes your Reading Friends data, your synced page and your notification settings from our cloud storage first, then your account. You can also stop sharing at any time in the app. To request deletion by other means, email the address above.

## 5. Permissions

The app does not request access to your camera, microphone, contacts, location or files. It asks to show notifications only when you turn a notification on, and may start briefly after the device restarts to restore your reminders. It uses an internet connection only for the optional sign-in, page sync, Reading Friends and friend notification features.

## 6. Third-party services

When you use the optional account features, data is processed by Google (Firebase Authentication, Cloud Firestore, Cloud Messaging, Google Sign-In) under [Google's Privacy Policy](https://policies.google.com/privacy). Friend notifications are sent by our server on [Cloudflare](https://www.cloudflare.com/privacypolicy/). No other third-party services receive your data.

## 7. Quran text

The Mushaf pages are the Madinah Mushaf (Hafs) digital edition published by the King Fahd Glorious Qur'an Printing Complex, shown unmodified. The app does not alter them.

## 8. Children

The app is suitable for all ages and does not knowingly collect personal information from children under 13. Without signing in, no personal information is collected at all. Parents who believe a child has created an account can contact us to have it deleted.

## 9. Security

Cloud data is protected by Firebase security rules that allow each user to read and write only their own data, and friends' summaries only after friendship is accepted. No method of storage is perfectly secure, but we limit what is stored to the minimum above.

## 10. Changes to this policy

If this policy changes, we will update the date above and publish the new version in the app's store listing.

---

# سياسة الخصوصية — قلم القرآن

**آخر تحديث:** 14 ديسمبر 2026

قلم القرآن ("التطبيق") تطبيق لقراءة المصحف على أندرويد، يتيح الكتابة والتظليل والرسم على صفحات مصحف المدينة. توضح هذه السياسة ما يستخدمه التطبيق من معلومات وما لا يستخدمه.

**للتواصل:** [بريدك الإلكتروني]

## 1. ملخص

- يعمل التطبيق كاملًا **بدون حساب وبدون إنترنت**.
- تُحفظ ملاحظاتك ورسومك وعلاماتك المرجعية وهدفك اليومي وإعداداتك **على جهازك فقط**.
- إذا اخترت تسجيل الدخول، يُحفظ **رقم آخر صفحة قرأتها** في السحابة أيضًا لتتابع القراءة على أجهزتك الأخرى، ولا يقرؤه غيرك.
- وإذا استخدمت ميزة **أصدقاء القراءة** الاختيارية، يُحفظ ملخص بسيط لقراءتك في السحابة ولا يظهر إلا لأصدقائك الذين قبلتهم.
- لا نعرض إعلانات، ولا نبيع البيانات، ولا نستخدم أدوات تحليل أو تتبع.

## 2. معلومات تبقى على جهازك فقط

لا تغادر البيانات التالية جهازك:

- ملاحظاتك وتظليلك ورسومك بخط اليد
- العلامات المرجعية
- هدفك اليومي وتقدم قراءتك
- إعدادات التطبيق (المظهر وخيارات القلم وتخطيط الصفحة)

يُحفظ رقم آخر صفحة قرأتها على جهازك أيضًا، ولا يغادره إلا إذا سجلت الدخول (انظر أدناه).

يؤدي حذف التطبيق إلى حذف هذه البيانات.

التذكير اليومي وتنبيه السلسلة، إن فعّلتهما، يُنشآن على جهازك ولا يرسلان شيئًا إلى أي مكان.

## 3. الحساب الاختياري: مزامنة الصفحة وأصدقاء القراءة

تسجيل الدخول اختياري، ويمكنك الدخول بحساب Google أو بالبريد الإلكتروني وكلمة المرور، ويستخدم التطبيق عندئذ خدمات Google Firebase (المصادقة وCloud Firestore).

**مزامنة الصفحة** تعمل ما دمت مسجلًا الدخول، فتحفظ معرّف حسابك ورقم آخر صفحة قرأتها ووقت وصولك إليها، لتتابع القراءة على أجهزتك الأخرى المسجلة بالحساب نفسه. لا يقرؤها غيرك، وتسجيل الخروج يوقف المزامنة من ذلك الجهاز.

وإذا فعّلت **أصدقاء القراءة**، يخزّن التطبيق:

- معرّف حسابك والاسم الذي تختاره (حتى 40 حرفًا)
- رمز الدعوة الخاص بك
- ملخصًا يوميًا: عدد صفحات المصحف المقروءة اليوم وهدفك اليومي وسلاسل قراءتك
- طلبات الصداقة والصداقات بينك وبين المستخدمين الآخرين
- التذكيرات والتحديات المشتركة التي ترسلها أو تستقبلها

**إشعارات الأصدقاء** متوقفة حتى تفعّلها. عندئذ يحفظ التطبيق لكل جهاز من أجهزتك عنوانًا للإشعارات (رمز Firebase Cloud Messaging) والإشعارات التي اخترتها وساعات الهدوء وفرق منطقتك الزمنية. وعند إتمامك وِردك أو إرسالك تذكيرًا، يُبلغ التطبيق خادم الإشعارات الخاص بنا (على Cloudflare Workers) مرسلًا رمز تسجيل دخولك الذي يعرّف حسابك وقد يتضمن بريدك الإلكتروني. يتحقق الخادم منه ويقرأ ما يحتاجه من Firestore ويرسل الإشعارات عبر Firebase Cloud Messaging، ويحفظ أسماء الأصدقاء الذين أخبرتك بهم كي لا تكرر الخبر. وقد يُشعَر أصدقاؤك المقبولون عند إتمامك وِردك (فقط ما دمت تشارك ملخصك) أو عند إرسالك تذكيرًا لهم. وإيقاف هذه الإشعارات أو تسجيل الخروج يحذف عنوان الجهاز.

لا يرى هذا الملخص إلا الأصدقاء الذين قبلت طلبهم. ولا يتضمن ملاحظاتك أو رسومك أو علاماتك المرجعية أو آخر صفحة وصلت إليها أو أي الصفحات قرأت. ولا يستطيع المستخدمون الآخرون رؤية بريدك الإلكتروني.

يزوّد تسجيل الدخول عبر Google التطبيق بمعرّف حسابك، وقد يزوّده ببريدك واسمك، ونستخدمها فقط لتسجيل دخولك. وإذا دخلت بالبريد الإلكتروني، تحفظ خدمة مصادقة Firebase بريدك وتتولى كلمة المرور، ولا يحفظ التطبيق كلمة المرور.

## 4. حذف بياناتك

يمكنك حذف حسابك من شاشة الحساب في التطبيق، فتُحذف بيانات أصدقاء القراءة ورقم الصفحة المتزامن وإعدادات الإشعارات من التخزين السحابي أولًا ثم الحساب. ويمكنك إيقاف المشاركة في أي وقت من التطبيق. لطلب الحذف بطريقة أخرى، راسلنا على البريد أعلاه.

## 5. الأذونات

لا يطلب التطبيق الوصول إلى الكاميرا أو الميكروفون أو جهات الاتصال أو الموقع أو الملفات. ويطلب إذن الإشعارات فقط حين تفعّل أحدها، وقد يعمل لحظات بعد إعادة تشغيل الجهاز لاستعادة تذكيراتك. ويستخدم الإنترنت فقط لتسجيل الدخول الاختياري ومزامنة الصفحة وميزة أصدقاء القراءة وإشعاراتها.

## 6. خدمات الطرف الثالث

عند استخدام ميزات الحساب الاختيارية، تعالج Google البيانات (Firebase Authentication وCloud Firestore وCloud Messaging وGoogle Sign-In) وفق [سياسة خصوصية Google](https://policies.google.com/privacy). ويرسل إشعارات الأصدقاء خادمُنا على [Cloudflare](https://www.cloudflare.com/privacypolicy/). ولا تتلقى أي جهة خارجية أخرى بياناتك.

## 7. نص القرآن

صفحات المصحف هي النسخة الرقمية لمصحف المدينة (رواية حفص) الصادرة عن مجمع الملك فهد لطباعة المصحف الشريف، وتُعرض دون تعديل.

## 8. الأطفال

التطبيق مناسب لجميع الأعمار ولا يجمع عن قصد معلومات شخصية من الأطفال دون 13 عامًا. وبدون تسجيل الدخول لا تُجمع أي معلومات شخصية. وعلى أولياء الأمور الذين يظنون أن طفلهم أنشأ حسابًا التواصل معنا لحذفه.

## 9. الأمان

تحمي قواعد أمان Firebase البيانات السحابية، فلا يقرأ كل مستخدم أو يكتب إلا بياناته، ولا تظهر ملخصات الأصدقاء إلا بعد قبول الصداقة. لا توجد طريقة تخزين آمنة تمامًا، لكننا نقصر ما يُخزَّن على الحد الأدنى المذكور أعلاه.

## 10. تغييرات السياسة

إذا تغيرت هذه السياسة فسنحدّث التاريخ أعلاه وننشر النسخة الجديدة في صفحة التطبيق على المتجر.
