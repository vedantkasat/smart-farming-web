# Store listing text for Google Play in English, Hindi and Marathi.
# python3 play-store/listing.py checks the Play length limits and writes
# play-store/store-listing.md (paste each field into Play Console).
TITLE_MAX, SHORT_MAX, FULL_MAX = 30, 80, 4000

L = {
  'en-IN': dict(
    name='English (India), en-IN',
    title='Smart Farming: Irrigation',
    short='Soil moisture, automatic pump control and leaf disease checks for your field.',
    full='''Smart Farming watches your field's soil moisture and runs the irrigation pump for you. It works with the Group B-18 ESP32 field controller, and it has an offline demo that runs without any hardware.

What it does
• Dashboard: soil moisture, temperature, humidity and the pump, live, with the dry limit for your crop.
• Automatic irrigation: in Auto the pump starts when the soil reaches the dry limit for your crop, growth stage and soil type, and stops at field capacity. A maximum run time and sensor fault checks keep the pump safe.
• Manual control: switch the pump on or off from your phone, with a confirm step.
• History: charts of moisture, temperature and humidity, and a log of every pump run.
• Alerts: dry soil, sensor faults, a pump that ran too long, and disease found in a leaf check.
• Leaf check: take a photo of a leaf of tomato, potato, maize, grape or bell pepper, and the app checks it for common diseases. The photo is checked on your phone and is never uploaded.
• Ask an expert: ask about irrigation, the pump or crop care in your own words. Answers use your farm's live data. The app never names spray products or doses; for those it points you to the Kisan Call Centre (1800-180-1551).
• English, Hindi and Marathi everywhere, including alerts and chat.

About the project
Smart Farming is a final-year engineering project by Group B-18 at AISSMS Institute of Information Technology, Pune. Live farm data is for team accounts. Everyone else can use the whole app in the offline demo.

Leaf check results come from a machine learning model and can be wrong. Confirm a disease with your local Krishi Vigyan Kendra (KVK) before any treatment.''',
  ),
  'hi-IN': dict(
    name='Hindi, hi-IN',
    title='स्मार्ट खेती: सिंचाई',
    short='आपके खेत की मिट्टी की नमी, अपने आप चलने वाला पंप और पत्तियों के रोग की जांच।',
    full='''स्मार्ट खेती आपके खेत की मिट्टी की नमी देखती है और आपके लिए सिंचाई पंप चलाती है। यह ग्रुप B-18 के ESP32 फील्ड कंट्रोलर के साथ काम करती है, और इसमें एक ऑफ़लाइन डेमो भी है जो बिना किसी हार्डवेयर के चलता है।

यह क्या करती है
• डैशबोर्ड: मिट्टी की नमी, तापमान, आर्द्रता और पंप की स्थिति, लाइव, आपकी फसल की सूखी सीमा के साथ।
• अपने आप सिंचाई: ऑटो में पंप तब चालू होता है जब मिट्टी आपकी फसल, फसल की अवस्था और मिट्टी के प्रकार की सूखी सीमा तक पहुंचती है, और फील्ड कैपेसिटी पर बंद हो जाता है। अधिकतम चलने का समय और सेंसर की खराबी की जांच पंप को सुरक्षित रखते हैं।
• हाथ से नियंत्रण: अपने फ़ोन से पंप चालू या बंद करें, पुष्टि के साथ।
• इतिहास: नमी, तापमान और आर्द्रता के चार्ट, और पंप के हर बार चलने का रिकॉर्ड।
• अलर्ट: सूखी मिट्टी, सेंसर की खराबी, बहुत देर तक चला पंप, और पत्ती जांच में मिला रोग।
• पत्ती जांच: टमाटर, आलू, मक्का, अंगूर या शिमला मिर्च की पत्ती की फ़ोटो लें, और ऐप आम रोगों की जांच करता है। फ़ोटो आपके फ़ोन पर ही जांची जाती है और कभी अपलोड नहीं होती।
• विशेषज्ञ से पूछें: सिंचाई, पंप या फसल की देखभाल के बारे में अपने शब्दों में पूछें। जवाब आपके खेत के ताज़ा डेटा पर आधारित होते हैं। ऐप कभी दवा का नाम या मात्रा नहीं बताता; उसके लिए वह किसान कॉल सेंटर (1800-180-1551) का नंबर देता है।
• हर जगह अंग्रेज़ी, हिंदी और मराठी, अलर्ट और चैट समेत।

प्रोजेक्ट के बारे में
स्मार्ट खेती AISSMS इंस्टीट्यूट ऑफ़ इन्फ़ॉर्मेशन टेक्नोलॉजी, पुणे के ग्रुप B-18 का अंतिम वर्ष का इंजीनियरिंग प्रोजेक्ट है। खेत का लाइव डेटा टीम खातों के लिए है। बाकी सभी ऑफ़लाइन डेमो में पूरा ऐप इस्तेमाल कर सकते हैं।

पत्ती जांच के नतीजे एक मशीन लर्निंग मॉडल से आते हैं और गलत हो सकते हैं। कोई भी इलाज करने से पहले रोग की पुष्टि अपने नज़दीकी कृषि विज्ञान केंद्र (KVK) से करें।''',
  ),
  'mr-IN': dict(
    name='Marathi, mr-IN',
    title='स्मार्ट शेती: सिंचन',
    short='शेतातील मातीचा ओलावा, आपोआप चालणारा पंप आणि पानांवरील रोगांची तपासणी.',
    full='''स्मार्ट शेती तुमच्या शेतातील मातीचा ओलावा पाहते आणि तुमच्यासाठी सिंचन पंप चालवते. ती गट B-18 च्या ESP32 फील्ड कंट्रोलरसोबत काम करते, आणि त्यात एक ऑफलाइन डेमोही आहे जो कोणत्याही हार्डवेअरशिवाय चालतो.

ती काय करते
• डॅशबोर्ड: मातीचा ओलावा, तापमान, आर्द्रता आणि पंपाची स्थिती, लाइव्ह, तुमच्या पिकाच्या कोरड्या मर्यादेसह.
• आपोआप सिंचन: ऑटोमध्ये माती तुमचे पीक, पिकाची अवस्था आणि मातीचा प्रकार यांच्या कोरड्या मर्यादेपर्यंत पोहोचली की पंप सुरू होतो, आणि फील्ड कॅपॅसिटीला बंद होतो. जास्तीत जास्त चालण्याची वेळ आणि सेन्सर बिघाडाची तपासणी पंप सुरक्षित ठेवतात.
• हाताने नियंत्रण: तुमच्या फोनवरून पंप सुरू किंवा बंद करा, खात्री करूनच.
• इतिहास: ओलावा, तापमान आणि आर्द्रतेचे आलेख, आणि पंप प्रत्येक वेळी चालल्याची नोंद.
• अलर्ट: कोरडी माती, सेन्सर बिघाड, खूप वेळ चाललेला पंप, आणि पान तपासणीत सापडलेला रोग.
• पान तपासणी: टोमॅटो, बटाटा, मका, द्राक्ष किंवा ढोबळी मिरचीच्या पानाचा फोटो घ्या, आणि ॲप सामान्य रोगांची तपासणी करते. फोटो तुमच्या फोनवरच तपासला जातो आणि कधीही अपलोड होत नाही.
• तज्ज्ञांना विचारा: सिंचन, पंप किंवा पिकाच्या काळजीबद्दल तुमच्या शब्दांत विचारा. उत्तरे तुमच्या शेताच्या ताज्या माहितीवर आधारित असतात. ॲप कधीही फवारणीच्या औषधाचे नाव किंवा प्रमाण सांगत नाही; त्यासाठी ते किसान कॉल सेंटरचा (1800-180-1551) नंबर देते.
• सगळीकडे इंग्रजी, हिंदी आणि मराठी, अलर्ट आणि चॅटसह.

प्रकल्पाविषयी
स्मार्ट शेती हा AISSMS इन्स्टिट्यूट ऑफ इन्फॉर्मेशन टेक्नॉलॉजी, पुणे येथील गट B-18 चा अंतिम वर्षाचा अभियांत्रिकी प्रकल्प आहे. शेताची लाइव्ह माहिती टीम खात्यांसाठी आहे. इतर सर्वजण ऑफलाइन डेमोमध्ये संपूर्ण ॲप वापरू शकतात.

पान तपासणीचे निकाल मशीन लर्निंग मॉडेलमधून येतात आणि चुकीचे असू शकतात. कोणताही उपचार करण्यापूर्वी रोगाची खात्री तुमच्या जवळच्या कृषी विज्ञान केंद्राकडून (KVK) करून घ्या.''',
  ),
}

def main():
    import pathlib, sys
    bad = []
    out = ['# Google Play store listing', '',
           'Made by `python3 play-store/listing.py` from `play-store/listing.py`; edit that file, not this one.',
           'In Play Console: Grow users > Store presence > Main store listing. Add Hindi and Marathi with Manage translations > Add your own translations.', '']
    for code, d in L.items():
        n = {k: len(d[k]) for k in ('title', 'short', 'full')}
        for k, mx in (('title', TITLE_MAX), ('short', SHORT_MAX), ('full', FULL_MAX)):
            if n[k] > mx: bad.append(f'{code} {k}: {n[k]} > {mx}')
        out += [f'## {d["name"]}', '',
                f'**App name** ({n["title"]}/{TITLE_MAX})', '', '```', d['title'], '```', '',
                f'**Short description** ({n["short"]}/{SHORT_MAX})', '', '```', d['short'], '```', '',
                f'**Full description** ({n["full"]}/{FULL_MAX})', '', '```', d['full'], '```', '']
    out += ['## Graphics', '',
            '| Asset | Play needs | File |', '|---|---|---|',
            '| App icon | 512 x 512 PNG, 32-bit, up to 1 MB | `play-store/art/icon-512.png` |',
            '| Feature graphic | 1024 x 500 PNG or JPEG, up to 15 MB | `play-store/art/feature-graphic.png` |',
            '| Phone screenshots | 2 to 8 per language, 320 to 3840 px, at most 2:1 | `play-store-screenshots` artifact of the CI run (`flutter_app/build/screenshots/<lang>-*.png`, 1080 x 1920) |', '',
            'Upload the English screenshots to the default listing and the Hindi and Marathi ones to their translations.', '']
    pathlib.Path(__file__).with_name('store-listing.md').write_text('\n'.join(out))
    if bad:
        print('Too long for Google Play:', *bad, sep='\n  '); sys.exit(1)
    for code, d in L.items():
        print(code, len(d['title']), len(d['short']), len(d['full']))

if __name__ == '__main__':
    main()
