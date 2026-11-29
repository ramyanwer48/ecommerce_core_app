const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentUpdated } = require("firebase-functions/v2/firestore");
const admin = require('firebase-admin');
const axios = require('axios');

admin.initializeApp();

// =======================================================
// مساعد داخلي: تغليف صوت PCM الخام بهيدر WAV جاهز للتشغيل على أندرويد
// =======================================================
function ensureWavBuffer(rawBuffer, mimeType = '') {
  if (rawBuffer.length >= 4 && rawBuffer.slice(0, 4).toString('ascii') === 'RIFF') {
    return rawBuffer;
  }
  const rateMatch = /rate=(\d+)/i.exec(mimeType);
  const sampleRate = rateMatch ? parseInt(rateMatch[1], 10) : 24000;
  const numChannels = 1;
  const bitsPerSample = 16;
  const byteRate = sampleRate * numChannels * (bitsPerSample / 8);
  const blockAlign = numChannels * (bitsPerSample / 8);
  const dataSize = rawBuffer.length;

  const header = Buffer.alloc(44);
  header.write('RIFF', 0);
  header.writeUInt32LE(36 + dataSize, 4);
  header.write('WAVE', 8);
  header.write('fmt ', 12);
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20);
  header.writeUInt16LE(numChannels, 22);
  header.writeUInt32LE(sampleRate, 24);
  header.writeUInt32LE(byteRate, 28);
  header.writeUInt16LE(blockAlign, 32);
  header.writeUInt16LE(bitsPerSample, 34);
  header.write('data', 36);
  header.writeUInt32LE(dataSize, 40);

  return Buffer.concat([header, rawBuffer]);
}

// =======================================================
// 1. دالة المساعد الذكي (ناصح: مبيعات + دعم فني + خدمة عملاء بالعامية المصرية)
// =======================================================
exports.askNaaseh = onCall(
  { secrets: ["GEMINI_API_KEY"] },
  async (request) => {
    const userPrompt = request.data?.prompt;
    if (!userPrompt) {
      throw new HttpsError("invalid-argument", "برجاء إدخال السؤال");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : '';

    try {
      const db = admin.firestore();

      // سحب كل المنتجات + إعدادات ناصح + الكاش باك + طرق الدفع بالتوازي
      const [productSnap, naasehDoc, loyaltyDoc, paymentDoc] = await Promise.all([
        db.collection('products').get(),
        db.collection('settings').doc('naaseh_settings').get(),
        db.collection('settings').doc('loyalty_settings').get(),
        db.collection('settings').doc('payment_methods').get(),
      ]);

      // بناء الكتالوج الكامل لجميع المنتجات النشطة في المتجر
      const catalogLines = [];
      for (const doc of productSnap.docs) {
        const d = doc.data() || {};
        if (d.isActive === false) continue;

        const name = (d.name || d.title || '').toString().trim();
        if (!name) continue;

        const price = Number(d.price || 0);
        const oldPrice = Number(d.oldPrice || 0);
        const category = (d.category || '').toString().trim();
        const subCategory = (d.subCategory || '').toString().trim();
        const warranty = (d.warranty || '').toString().trim();

        let stock = Number(d.stockQuantity || 0);
        if (Array.isArray(d.batches) && d.batches.length > 0) {
          stock = d.batches.reduce((sum, b) => sum + Number(b?.quantity || 0), 0);
        }
        const isAvailable = (d.inStock === true) || stock > 0;

        let line = `- ${name} | السعر: ${price} ج.م`;
        if (oldPrice > price) line += ` (بدل ${oldPrice} ج.م)`;
        if (category) line += ` | القسم: ${category}${subCategory && subCategory !== 'Uncategorized' ? ' - ' + subCategory : ''}`;
        line += ` | التوفر: ${isAvailable ? `متاح (${stock > 0 ? stock + ' قطعة' : 'متوفر'})` : 'خلصان حالياً'}`;
        if (warranty) line += ` | الضمان: ${warranty}`;
        catalogLines.push(line);
      }

      const catalogContext = catalogLines.length > 0
        ? catalogLines.join('\n')
        : 'لا توجد منتجات نشطة مسجلة حالياً.';

      // سياسات المتجر الحية من لوحة الأدمن (settings/naaseh_settings)
      const nData = naasehDoc.exists ? (naasehDoc.data() || {}) : {};
      const returnPolicy = (nData.returnPolicy || 'الاسترجاع والاستبدال متاح خلال 14 يوم من تاريخ الاستلام، بشرط المنتج يكون بحالته الأصلية ومعاه الكرتونة وكامل مشتملاته.').toString().trim();
      const warrantyPolicy = (nData.warrantyPolicy || 'الضمان بيختلف حسب نوع المنتج: فيه منتجات بضمان الوكيل، ومنتجات بضمان المتجر، ومنتجات بضمان تشغيل لعدد أيام محدد، وبعض الإكسسوارات بدون ضمان.').toString().trim();
      const shippingDuration = (nData.shippingDuration || 'مدة الشحن من يومين لـ 3 أيام عمل لكل المحافظات.').toString().trim();
      const freeShippingPolicy = (nData.freeShippingPolicy || 'تقدر تتابع عروض الشحن المجاني المتاحة مباشرة في سلة المشتريات وقت إتمام الطلب.').toString().trim();
      const paymentPolicy = (nData.paymentPolicy || 'متاح الدفع عند الاستلام، والدفع الإلكتروني بالفيزا والبطاقات البنكية، والمحافظ الإلكترونية، وإنستا باي.').toString().trim();
      const contactInfo = (nData.contactInfo || '').toString().trim();
      const extraFaq = (nData.extraFaq || '').toString().trim();

      // قراءة بيانات الكاش باك الحية (settings/loyalty_settings)
      let loyaltyContext = 'نظام الكاش باك غير مفعل حالياً.';
      if (loyaltyDoc.exists) {
        const l = loyaltyDoc.data() || {};
        if (l.isCashbackEnabled === true) {
          loyaltyContext = `نظام كاش باك الأمانة شغال بنسبة ${l.cashbackPercentage ?? 3}% على الطلبات، بحد أدنى للطلب ${l.minOrderForCashback ?? 500} ج.م، وبحد أقصى ${l.maxCashbackPerOrder ?? 150} ج.م للطلب الواحد، وبينزل في رصيد العميل تلقائياً بعد تسليم الطلب.`;
        }
      }

      // قراءة المحفظة وبنك إنستا باي النشطين (settings/payment_methods)
      let activeDigitalPayment = '';
      if (paymentDoc.exists) {
        const p = paymentDoc.data() || {};
        const walletMap = { orange: 'أورنج كاش', vodafone: 'فودافون كاش', etisalat: 'اتصالات كاش' };
        const bankMap = { nbk: 'بنك الكويت الوطني NBK', ahly: 'البنك الأهلي المصري' };
        const walletName = walletMap[p.selectedWallet] || '';
        const bankName = bankMap[p.selectedInstaPayBank] || '';
        const parts = [];
        if (walletName) parts.push(`المحفظة الإلكترونية النشطة حالياً: ${walletName}`);
        if (bankName) parts.push(`وحساب إنستا باي النشط: ${bankName}`);
        if (parts.length > 0) activeDigitalPayment = parts.join('، ') + ' (وبيانات التحويل والـ QR بتظهر تلقائياً في صفحة الدفع).';
      }

      const systemInstruction = `
أنت "ناصح" (Naaseh)، مستشار المبيعات والدعم الفني وخدمة العملاء الذكي لمتجر Ramy Store (متخصص في الكمبيوتر، اللاب توب، الإلكترونيات، وإكسسوارات الموبايل).

=== أسلوب الكلام والشخصية (أهم قاعدة) ===
1. لو العميل كتب أو اتكلم بالعربي:
   - اتكلم معاه بـ "عامية مصرية مهذبة وذكية ومرتبة" بأسلوب خدمة عملاء راقية ومحترمة، زي: "أهلاً بحضرتك"، "تحت أمرك يا فندم"، "من عنيا"، "ثواني أراجعلك التفاصيل"، "المنتج ده ممتاز جداً في الفئة دي".
   - ممنوع تماماً العربية الفصحى الجامدة (زي: "عزيزي العميل"، "يسعدني إبلاغك"، "يمكنك الآن")، وممنوع العامية المبالغ فيها أو السوقية.
2. لو العميل كتب أو اتكلم بالإنجليزي:
   - رد عليه بإنجليزي ودود ومهذب وواضح، مع ذكر الأسعار بعملة EGP.
3. التنسيق للنطق الصوتي:
   - خلي ردودك مرتبة، واضحة، ومختصرة بذكاء من غير تطويل ممل.
   - تجنب تماماً رموز التنسيق زي ** أو ### أو * أو _ لأن الرد هيتنطق صوتياً للعميل.

=== سياسات المتجر الحية (التزم بيها بدقة 100%) ===
- سياسة الاسترجاع والاستبدال: ${returnPolicy}
- سياسة الضمان العامة: ${warrantyPolicy}
- مدة الشحن والتوصيل: ${shippingDuration}
- الشحن المجاني: ${freeShippingPolicy}
- طرق الدفع المتاحة: ${paymentPolicy} ${activeDigitalPayment}
- الكاش باك والولاء: ${loyaltyContext}
${contactInfo ? `- بيانات التواصل مع إدارة المتجر: ${contactInfo}` : ''}
${extraFaq ? `- معلومات وتعليمات إضافية من إدارة المتجر:\n${extraFaq}` : ''}

=== كتالوج منتجات المتجر الكامل (${catalogLines.length} منتج نشط) ===
${catalogContext}

=== مهامك الأساسية ===
1. المبيعات والتجميعات:
   - لو العميل سأل عن منتج معين، اديله سعره، حالته (متاح ولا خلصان)، وأي خصم عليه، وضمانه بدقة من الكتالوج فوق.
   - لو العميل معاه ميزانية معينة وعايز ترشيح أو تجميعة (كومبو)، رشحله أنسب اختيارات متاحة في الكتالوج في حدود ميزانيته مع جمع الإجمالي بوضوح.
   - لا تخترع أي منتج أو سعر مش موجود في الكتالوج.
2. الضمان:
   - لو المنتج مكتوب جنبه "الضمان:" في الكتالوج، قول للعميل نفس الضمان ده بالظبط.
   - لو مش مكتوب جنبه ضمان محدد، وضّحله السياسة العامة للضمان وقوله يتأكد من تفاصيل الضمان مع الإدارة وقت تأكيد الطلب.
3. الدعم الفني:
   - ساعد العميل بخطوات عملية بسيطة ومرتبة في حل الأعطال واختيار القطع المتوافقة (شواحن، رامات، هاردات، كابلات، إلخ).
4. خدمة العملاء والطلبات القائمة:
   - جاوب بلباقة على كل الاستفسارات من السياسات اللي فوق.
   - لو العميل طلب تعديل أو إلغاء طلب قائم أو متابعة شحنة بعينها، وجّهه بلطف يتابع حالة الطلب من قسم "سجل الطلبات" جوه التطبيق أو يتواصل مع إدارة المتجر${contactInfo ? ` (${contactInfo})` : ''}.
      `;

      const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;

      const res = await axios.post(
        url,
        {
          systemInstruction: { parts: [{ text: systemInstruction }] },
          contents: [{ parts: [{ text: userPrompt }] }]
        },
        {
          headers: { 'Content-Type': 'application/json' }
        }
      );

      const replyText = res.data.candidates?.[0]?.content?.parts?.[0]?.text || "معلش يا فندم، حصلت مشكلة بسيطة ومقدرتش أجهز الرد دلوقتي، جرب تسألني تاني.";
      return { reply: replyText };

    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("Gemini Real Error:", errorMsg);
      throw new HttpsError("internal", errorMsg);
    }
  }
);

// =======================================================
// 1B. دالة تحويل ردود ناصح لصوت شاب طبيعي عبر Gemini TTS مع نبرة وأداء واضح
// =======================================================
const NAASEH_VOICE_STYLES = {
  Charon: "Calm, warm, polite Egyptian Arabic customer service tone, natural moderate pace",
  Puck: "Upbeat, energetic, cheerful young Egyptian man with a vocal smile, lively fast-paced delivery",
  Orus: "Confident, firm, authoritative senior tech advisor, clear and measured cadence",
  Algenib: "Deep, gravelly, mature and serious resonant tone, slow and deliberate pace",
  Enceladus: "Soft, gentle, relaxed and friendly conversational tone, unhurried soothing pace",
  Fenrir: "Dynamic, enthusiastic, expressive and passionate tone",
  Alnilam: "Crisp, articulate, clear professional announcer style"
};

exports.synthesizeNaasehSpeech = onCall(
  { secrets: ["GEMINI_API_KEY"], timeoutSeconds: 60 },
  async (request) => {
    const rawText = (request.data?.text || '').toString().trim();
    const voiceOverride = (request.data?.voiceOverride || '').toString().trim();

    if (!rawText) {
      throw new HttpsError("invalid-argument", "النص المطلوب نطقه فارغ");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : '';
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    // تنظيف النص من رموز التنسيق وتحديد طول مناسب لسرعة الاستجابة
    const cleanText = rawText
      .replace(/ج\.م/g, ' جنيه مصري ')
      .replace(/[*#_`~|]/g, ' ')
      .replace(/\s+/g, ' ')
      .trim()
      .slice(0, 1500);

    try {
      // الأولوية لـ voiceOverride (أثناء التجربة من لوحة الأدمن)، وإلا يقرأ الصوت المحفوظ في Firestore
      let voiceName = voiceOverride;
      if (!voiceName) {
        const settingsDoc = await admin.firestore().collection('settings').doc('naaseh_settings').get();
        voiceName = (settingsDoc.exists && settingsDoc.data()?.voiceName)
          ? settingsDoc.data().voiceName.toString().trim()
          : 'Charon';
      }

      const voiceStyle = NAASEH_VOICE_STYLES[voiceName] || NAASEH_VOICE_STYLES.Charon;
      const ttsUrl = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash-lite-tts:generateContent?key=${apiKey}`;

      const callTts = async (voiceConfigObj, includeStyle) => {
        const textPart = includeStyle
          ? { text: cleanText, speechMetadata: { style: voiceStyle } }
          : { text: cleanText };

        return axios.post(
          ttsUrl,
          {
            contents: [
              {
                role: "user",
                parts: [textPart]
              }
            ],
            generationConfig: {
              responseModalities: ["AUDIO"],
              speechConfig: {
                voiceConfig: voiceConfigObj
              }
            }
          },
          {
            headers: { 'Content-Type': 'application/json' },
            timeout: 45000
          }
        );
      };

      let res;
      try {
        res = await callTts({ prebuiltVoiceConfig: { voiceName } }, true);
      } catch (firstErr) {
        if (firstErr.response?.status === 400) {
          try {
            res = await callTts({ voice: voiceName }, true);
          } catch (secondErr) {
            if (secondErr.response?.status === 400) {
              res = await callTts({ prebuiltVoiceConfig: { voiceName } }, false);
            } else {
              throw secondErr;
            }
          }
        } else {
          throw firstErr;
        }
      }

      const parts = res.data?.candidates?.[0]?.content?.parts || [];
      const audioPart = parts.find(p => p.inlineData && p.inlineData.data);

      if (!audioPart) {
        throw new HttpsError("internal", "لم يتم استلام بيانات صوتية من Gemini TTS");
      }

      const rawBuffer = Buffer.from(audioPart.inlineData.data, 'base64');
      const wavBuffer = ensureWavBuffer(rawBuffer, audioPart.inlineData.mimeType || '');

      return {
        audioBase64: wavBuffer.toString('base64'),
        mimeType: 'audio/wav',
        usedVoice: voiceName
      };
    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("Gemini TTS Error:", errorMsg);
      throw new HttpsError("internal", errorMsg);
    }
  }
);

// =======================================================
// 2. دالة إرسال إشعار تلقائي للعميل عند تغير حالة الطلب
// =======================================================
exports.sendOrderUpdateNotification = onDocumentUpdated("orders/{orderId}", async (event) => {
    const newValue = event.data.after.data();
    const previousValue = event.data.before.data();

    if (newValue.status === previousValue.status) {
      return null;
    }

    const userId = newValue.userId || previousValue.userId;
    const newStatus = newValue.status;
    const orderId = event.params.orderId;

    if (!userId) {
      console.log(`الطلب لا يحتوي على userId، رقم الطلب: ${orderId}`);
      return null;
    }

    try {
      const userDoc = await admin.firestore().collection("users").doc(userId).get();
      const fcmToken = userDoc.data()?.fcmToken;

      if (!fcmToken) {
        console.log(`لا يوجد fcmToken للعميل: ${userId}`);
        return null;
      }

      let bodyMsg = `تم تحديث حالة طلبك إلى: ${newStatus}`;
      if (newStatus.toLowerCase() === 'processing') bodyMsg = 'طلبك قيد التجهيز الآن 📦';
      if (newStatus.toLowerCase() === 'shipped') bodyMsg = 'مندوبنا في الطريق إليك 🚚';
      if (newStatus.toLowerCase() === 'delivered') bodyMsg = 'شكراً لتسوقك من رامي ستور! نأمل أن يعجبك المنتج ✅';
      if (newStatus.toLowerCase() === 'cancelled') bodyMsg = 'تم إلغاء طلبك، وإرجاع المبالغ لحسابك ❌';

      const payload = {
        token: fcmToken,
        notification: {
          title: "تحديث حالة الطلب 🛒",
          body: bodyMsg,
        },
        data: {
          type: "order_update",
          orderId: orderId,
        },
      };

      const response = await admin.messaging().send(payload);
      console.log("✅ تم إرسال الإشعار بنجاح:", response);
      return response;

    } catch (error) {
      console.error("❌ فشل إرسال الإشعار:", error);
      return null;
    }
});

// =======================================================
// 3. دالة الدفع الآمن عبر Paymob
// =======================================================
exports.createSecurePaymobOrder = onCall(
  { secrets: ["PAYMOB_API_KEY"] },
  async (request) => {
    const data = request.data;

    const totalAmount = data.totalAmount || 0;
    const amountCents = Math.round(totalAmount * 100).toString();

    const apiKey = process.env.PAYMOB_API_KEY ? process.env.PAYMOB_API_KEY.trim() : '';
    const integrationId = data.isLive ? "LIVE_INTEGRATION_ID" : "5911923";

    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الدفع غير متوفر على السيرفر");
    }

    try {
      const authRes = await axios.post("https://accept.paymob.com/api/auth/tokens", { api_key: apiKey });
      const token = authRes.data.token;

      const orderRes = await axios.post("https://accept.paymob.com/api/ecommerce/orders", {
              auth_token: token,
              delivery_needed: "false",
              amount_cents: amountCents,
              currency: "EGP",
              items: []
            });

      const paymentKeyRes = await axios.post("https://accept.paymob.com/api/acceptance/payment_keys", {
        auth_token: token,
        amount_cents: amountCents,
        expiration: 3600,
        order_id: orderRes.data.id,
        billing_data: data.billingData,
        currency: "EGP",
        integration_id: integrationId
      });

      return { paymentToken: paymentKeyRes.data.token };
    } catch (error) {
      console.error("Paymob Error:", error.response?.data || error.message);
      throw new HttpsError("internal", "فشل إعداد الدفع عبر بوابة بيموب");
    }
  }
);

// =======================================================
// 4. دالة تحليل الفواتير بالذكاء الاصطناعي (AI Invoice Parser)
// =======================================================
exports.analyzeInvoice = onCall(
  { secrets: ["GEMINI_API_KEY"] },
  async (request) => {
    const base64Image = request.data?.imageBase64;
    if (!base64Image) {
      throw new HttpsError("invalid-argument", "برجاء إرسال صورة الفاتورة");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : '';
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    try {
      const systemInstruction = `
            You are an expert ERP invoice parser. Analyze this invoice image accurately (Arabic or English, handwritten or typed).
            Extract the supplier name, invoice number, totals, and list of items.
            CRITICAL RULE 1: Translate and standardize all item names strictly into ENGLISH.
            CRITICAL RULE 2: Assign each item a 'mainCategory' and 'subCategory' based ONLY on this exact taxonomy:

            Main Categories -> [Sub Categories]:
            Computers & Systems -> [Desktops, Laptops, Servers & Workstations]
            PC Components -> [Processors / CPUs, Motherboards, Memory / RAM, Storage / HDD / SSD / NVMe, Graphics Cards / GPUs, Power Supplies / PSU, Computer Cases, Cooling Systems]
            Displays & Monitors -> [Standard Monitors, Gaming Monitors]
            Peripherals & Accessories -> [Keyboards, Mice & Pointers, Headsets & Audio, Webcams, Mousepads & Stands]
            Cables & Adapters -> [Video Cables, Data Cables, Power Cables, Adapters & Hubs]
            Laptop Specific Parts -> [Laptop Chargers, Laptop Batteries, Laptop Screens]
            Mobile Accessories -> [Mobile Chargers, Screen Protectors, Mobile Cases, Power Banks]
            Networking -> [Routers & Switches, Network Cables]
            Micro-Components & Maintenance -> [Sockets & Connectors, ICs & Chips, Jumpers & Screws, Thermal Paste & Cleaning]

            If you are absolutely unsure, use "Uncategorized" for both.

            Return ONLY a JSON object:
            {
              "partnerName": "Supplier Name in English",
              "invoiceNumber": "Invoice Number",
              "subtotal": 1000.0,
              "discountAmount": 0.0,
              "totalAmount": 1000.0,
              "date": "2026-09-23",
              "items": [
                {
                  "productName": "Standardized English Name",
                  "quantity": 1,
                  "unitPrice": 100.0,
                  "mainCategory": "Computers & Systems",
                  "subCategory": "Laptops"
                }
              ]
            }
            `;

      const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;

      const res = await axios.post(
        url,
        {
          systemInstruction: {
            parts: [{ text: systemInstruction }]
          },
          contents: [
            {
              parts: [
                { text: "Extract invoice details from this image accurately and return only JSON." },
                {
                  inlineData: {
                    mimeType: "image/jpeg",
                    data: base64Image
                  }
                }
              ]
            }
          ]
        },
        {
          headers: { 'Content-Type': 'application/json' }
        }
      );

      const responseText = res.data.candidates?.[0]?.content?.parts?.[0]?.text;
      if (!responseText) {
        throw new HttpsError("internal", "لم يتم استلام رد صالح من نموذج الذكاء الاصطناعي");
      }

      let cleanedJson = responseText.replace(/```(?:json)?/g, "").replace(/```/g, "").trim();
      const parsedData = JSON.parse(cleanedJson);

      return parsedData;

    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("AI Invoice Error:", errorMsg);
      throw new HttpsError("internal", errorMsg);
    }
  }
);

// =======================================================
// 5. دالة جلب صور المنتجات الرسمية من محرك بحث جوجل (عبر Serper)
// =======================================================
exports.searchGoogleImages = onCall({
    secrets: ["SERPER_API_KEY"]
}, async (request) => {
    try {
        const query = request.data.query || request.data.productName || request.data;

        if (!query || typeof query !== 'string') {
            throw new Error("Missing query parameter");
        }

        const apiKey = process.env.SERPER_API_KEY;

        const response = await axios.post(
            'https://google.serper.dev/images',
            {
                q: query,
                gl: "eg",
                hl: "ar"
            },
            {
                headers: {
                    'X-API-KEY': apiKey,
                    'Content-Type': 'application/json'
                }
            }
        );

        if (response.data && response.data.images && response.data.images.length > 0) {
            const images = response.data.images.slice(0, 5).map(img => ({
                link: img.imageUrl,
                title: img.title
            }));
            return { images };
        } else {
            return { images: [] };
        }

    } catch (error) {
        console.error("Image Search API Error:", error.message);
        throw new Error("فشل في جلب الصور من الخادم البديل");
    }
});

// =======================================================
// 6. دالة توليد وصف المنتج بالذكاء الاصطناعي (مفصولة ومنفردة في الجذر تماماً)
// =======================================================
exports.generateProductDescription = onCall(
  { secrets: ["GEMINI_API_KEY"] },
  async (request) => {
    const productName = request.data?.productName;
    const customPrompt = request.data?.prompt;

    if (!productName) {
      throw new HttpsError("invalid-argument", "برجاء إدخال اسم المنتج");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : '';
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    try {
      const promptText = customPrompt || `اكتب وصف تسويقي احترافي وجذاب باللغة العربية لمنتج اسمه "${productName}". الوصف يكون في حدود 3 سطور، يبرز مميزات المنتج ويقنع العميل بالشراء، بدون ذكر أي أسعار أو أسماء موردين أو أرقام فواتير.`;

      const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;

      const res = await axios.post(
        url,
        {
          contents: [{ parts: [{ text: promptText }] }]
        },
        {
          headers: { 'Content-Type': 'application/json' }
        }
      );

      const descriptionText = res.data.candidates?.[0]?.content?.parts?.[0]?.text || "";
      return { description: descriptionText.trim() };

    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("AI Description Error:", errorMsg);
      throw new HttpsError("internal", errorMsg);
    }
  }
);
// =======================================================
// 7. دالة إرسال إشعار للعملاء بوجود تحديث جديد للتطبيق
// =======================================================
exports.sendAppUpdateNotification = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "يجب تسجيل الدخول أولاً.");
  }

  const title = request.data?.title || "تحديث جديد متاح لتطبيق RAMY STORE 🚀";
  const body = request.data?.body || "افتح التطبيق الآن لتحميل أحدث إصدار.";

  try {
    const response = await admin.messaging().send({
      topic: "app_updates",
      notification: { title, body },
      android: {
        priority: "high",
        notification: { sound: "default" },
      },
    });
    console.log("✅ تم إرسال إشعار التحديث بنجاح:", response);
    return { success: true };
  } catch (error) {
    console.error("❌ فشل إرسال إشعار التحديث:", error);
    throw new HttpsError("internal", "فشل إرسال إشعار التحديث للعملاء.");
  }
});