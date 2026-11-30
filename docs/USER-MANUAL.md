# SchoolFlow User Manual (Hinglish)

Version 1.0 · 2026-11-30 · Hinglish, step by step. Screen aur button ke naam app ke jaise English mein hain.

## Shuru karne se pehle

SchoolFlow ek hi software hai jisme school ka paisa (fees, receipts, salary) aur padhai (attendance, marks, results, hostel) dono chalte hain. Har insaan ko sirf apne kaam ka menu dikhta hai, isliye dusre role ke screens aapko nahi milenge.

| Role | Kaun hai | Kya karta hai | Kya nahi kar sakta |
| --- | --- | --- | --- |
| Owner | School ka malik / director | Sab dekhna, login banana, password reset, Audit Trail, band din dobara kholna, settings | Har login par 2FA code dena zaroori hai |
| Manager (Principal) | Principal / office head | Students, staff, classes, exams, results, leave aur outpass approve karna | Paise ki entry nahi karta, sirf figures dekhta hai |
| Accountant | Hisaab dekhne wala | Fee collection, receipts, expenses, dues, bills, salary, Day Book | Students ya marks nahi badalta |
| Teacher | Class ya subject teacher | Apne section ki attendance, apne subject ke marks, leave ki application | Dusre ke section ya paise nahi dekhta |
| Warden | Teacher jise Manager hostel mein jodta hai | Night roll call, outpass, guardian visits, laundry | Paise nahi dekhta |
| Health staff | Jise Owner naam deta hai | Health Room visits | Sirf health records, aur har view log hota hai |

**Is manual ko kaise padhein:** pehle **Login aur password** wala hissa (sabke liye) aur **Internet jaye to kya karein** padhein. Phir sirf apne role wala hissa padhein. Har hissa step by step hai, aur screen aur button ke naam **bold** mein English mein hain, kyunki app poori tarah English mein hai.

**Pehle practice karein:** seekhne ke liye hamesha practice (demo) wale system par kaam karein, asli school ke data par nahi. Demo logins `owner`, `manager`, `accountant`, `teacher` (sab `@demo.school`) hain. Password Owner aapko aamne-saamne batayega, wo kahin likha nahi jata.

**Kuch kaam kabhi na karein:** apna password kisi ko na dein, aur kisi ke login se kaam na karein. Har entry par aapka naam audit mein likha jata hai.

## Login aur password (sabke liye)

**Pehli baar login**

1. Browser (Chrome ya Edge) mein school ka SchoolFlow address kholein.
2. **Username** (ya email) aur Owner ka diya hua **temporary password** daalein, phir **Sign in** dabayein.
3. App aapse turant apna naya password maangega. Apna **own password** banayein: kam se kam 10 characters, koi aam password nahi (jaise `password123`), aur apna naam nahi.
4. Naya password save karte hi aap apne menu par pahunch jayenge.

**Roz ka login aur logout**

1. Username aur password daalkar **Sign in** dabayein.
2. Kaam khatam hone par upar right mein apne naam ke paas **Sign out** dabayein. Shared PC (office, staff room) par ye har baar zaroori hai.
3. Agar 60 minute (school ki setting ke hisaab se kam ya zyada) kuch na karein, to SchoolFlow khud sign out kar deta hai. Phir se login karna hoga.

**Owner ke liye 2FA (authenticator app)**

1. Pehle login par ek **QR code** dikhta hai. Apne mobile ki authenticator app (Google Authenticator ya jo aap use karte hain) se scan karein.
2. App jo 6 digit ka code dikhaye, wo box mein daalein.
3. Ab har login par password ke baad ye 6 digit code dena hoga.
4. Ek hi Owner na rakhein. **Do Owners** rakhein, aur dono ka phone alag rakhein. Agar ek Owner ka phone kho jaye, to dusra Owner **Administration > Account Access > ⋯ > Reset two-factor** se uska 2FA reset kar sakta hai.

**Password bhool gaye?**

1. Apne Owner se kahein: **Administration > Account Access** mein aapke naam par **Reset password** dabayein.
2. Owner ko ek **temporary password** ek hi baar dikhta hai. Wo aapko batayein.
3. Us password se login karein. App pehle naya password banwayega, usse pehle aur kuch nahi khulta.

**Galat password baar baar daalne par kya hota hai**

- Kuch galat koshishon ke baad app thodi der rukne ko kahta hai (pehle 1 second, phir 2, 4, aur zyada, 60 second tak).
- Bahut zyada galat koshishon par **account lock** ho jata hai. Sirf Owner use **Administration > Account Access** mein **Unlock** se khol sakta hai.
- Dusra insaan aapke naam se galat koshish karke aapko roke, ye na ho, isliye lock account aur jagah (IP) dono dekhkar lagta hai.

**Sahi tareeke se kaam karne ke niyam**

- Apna password kisi ko na dein, aur kagaz par PC ke paas na likhein.
- Phone par SchoolFlow ko home screen par laga sakte hain: browser menu mein **Install** ya **Add to Home screen**. Jis phone ko aur log bhi use karte hain, usme offline attendance na lagayein, aur kaam ke baad sign out karein.
- Koi dikkat ho to page ke upar **Report a problem** dabayein. Jawab **Support Requests** mein milega. Agar bilkul kaam nahi kar paa rahe, to maintainer ko phone bhi karein.

## Teacher ke liye: attendance, marks, leave

Phone par bhi sab chalta hai. Teacher sirf apne section ki attendance aur apne subject ke marks dekh sakta hai.

**Roz ki attendance (class teacher)**

1. **Academics > Attendance** kholein. Aapka section aaj ki date par khulta hai.
2. **Mark all present** dabayein. Sab students present ho jayenge.
3. Jo student absent hai, uske naam par tap karein aur **Absent**, **Leave** ya **Sick** chunein. Zaroorat ho to remark (wajah) likhein.
4. **Save** dabayein. Screen par **Saved** dikhega.
5. Agar internet nahi hai, to **Saved on this device** dikhega. Fikar na karein, internet aate hi attendance apne aap bhej di jayegi (dekhein: **Internet jaye to kya karein**).

Dhyan rakhein:

- Aap sirf **aaj** ki attendance lagate hain. Beete din ki galti sudharni ho to Manager se kahein.
- Jis din holiday hai, us din attendance nahi lagti (holiday Manager **Communication > Events** mein dalta hai).
- Agar wahi sheet do device par bhari ho aur dono ki value alag ho, to Pending Sync mein Conflict dikhta hai ("Your other device saved a newer mark"). Sheet dobara kholkar sahi value dekh lein.

**Marks bharna**

1. **Academics > Marks** kholein, apna **exam** aur **subject** chunein.
2. Har student ke samne marks type karein. **Enter** dabane par agla student aata hai. Absent ke liye **A** likhein.
3. Agar marks full marks se zyada ho jayein to box **laal (red)** ho jata hai. Use sudharein.
4. **Save** dabayein aur confirm karein. Page reload ho jaye to bina save kiye hue marks wapas aa jate hain.
5. Sheet poori bhar jaye tab **Submit for verification** dabayein. Manager use verify karke **Publish** karega. Publish ke baad marks lock ho jate hain, phir aap nahi badal sakte.

**Leave ki application**

1. **Academics > Leave Applications** kholein.
2. **Apply for leave** dabayein. Apne liye ya apni class ke kisi student ke liye din aur wajah likhein.
3. Manager use **Approve** ya **Reject** karta hai. Jawab isi screen par dikhta hai.

**Apna hisaab (Overview mein)**

- **My Attendance:** aapki apni attendance, jis par salary banti hai.
- **My Account:** payslips aur advance ka hisaab.

**Agar attendance mein apna section na dikhe**

- Naya saal (Baisakh 1) shuru hone par jab tak naye saal ka class teacher set na ho, school pichhle saal ka class teacher hi chalata hai. Phir bhi section khali dikhe to Manager se kahein ki wo **Academics > Classes** mein aapko section ka class teacher bana de.

**Practice (pehle demo par)**

- [ ] Aaj ki attendance lagayein, ek student Absent aur ek Sick rakhkar save karein.
- [ ] Phone ka internet band karke ek mark badlein, save karein. Internet chalu karein aur **Pending Sync** khali hone tak dekhein.
- [ ] Apne subject ke marks bharkar sheet submit karein.
- [ ] Ek din ki leave ke liye apply karein.

## Accountant ke liye: paisa, receipt, Day Book, month end

**Roz ka kaam**

1. **Fee collection:** **Money In > Fee Collection** kholein. Student ka number ya naam type karein. Us ke khule dues oldest pehle dikhte hain.
2. Amount daalein. Discount dena ho to uski wajah (reason) likhna zaroori hai.
3. **Save receipt** dabayein aur confirm karein. A4 receipt khul jata hai. Do baar Save dabane par bhi do receipts nahi banti.
4. Receipt print karein (neeche print ke niyam dekhein). Agar wahi receipt dobara print karein, to us par **DUPLICATE** likha aata hai aur har print ka record rehta hai. Isliye ek baar khulne par ek hi baar print karein.
5. **Kisi aur se paisa** (donation, kiraya, aur income): **Money In > Journal Receipts**. Save ke baad A4 journal receipt khulti hai.
6. **Kharcha:** **Money Out > Payments and Expenses** mein head, amount, cash ya bank, aur bill number likhein. Suppliers ke liye **Money Out > Purchases** (bills) aur **Supplier Payments**.
7. **Students ko bikri** (uniform, kitaab): **Money In > Sales**.

**Din ka hisaab aur Day Book band karna**

1. **Compliance > Reports > Day Book** kholein (aaj ki date par khulta hai).
2. Receipts, payments, cash aur har bank ka total dekhein.
3. Tijori ka **cash gin kar** dekhein.
4. **Close the day** dabayein aur gina hua amount daalein. Agar farak aaye to wajah likhna zaroori hai.
5. Band din mein koi naya cash ya bank entry nahi ho sakti. Sirf **Owner** use **Reopen** (wajah ke saath) kar sakta hai.

**Galti ho jaye to**

- **Galat receipt ya voucher:** uske register mein jakar **Reverse** dabayein aur wajah likhein. Receipt number rehta hai, bas **REVERSED** dikhta hai. Phir sahi entry dobara karein. Paise ki entry kabhi delete nahi hoti.
- **Galat amount (due ya ledger mein):** **Money In > Reverse and Adjust** mein **Adjust** dabayein aur wajah likhein. Agar Owner ne approval chalu kiya hai to wo Owner ke approve karne tak ruka rehta hai.
- **Purani tareekh ki entry:** wajah ke saath ho sakti hai, jab tak wo din band na ho.

**Mahine ke ant mein**

1. **Dues:** **Generation > Dues** kholein. BS mahina, saari classes aur due date chunein, phir **Generate dues** dabayein. Do baar chalane par dues doguni nahi banti. Phir **Generate bills** aur **Print all bills**.
2. **Salary:** pehle **Academics > Employee Attendance** mein mahine ki attendance bharein. Phir **Generation > Salary Runs** mein **Calculate draft**, jaanch karein, **Verify** (isse salary post hoti hai), phir **Pay** ya **Pay all**, aur payslips print karein.
3. **Reports:** **Compliance > Reports** mein **Trial balance** kholein. Difference **Rs. 0.00** hona chahiye aur Reconciliation checks **OK** hone chahiye. Saath mein **Income and expense** aur **Outstanding** dekhein.
4. **Reminders:** **Money In > Collection Reminders** mein jin students par paisa baaki hai unko message ya SMS bhejein.

**Print ke niyam (ek hi printer, A4)**

- Chrome ya Edge, paper **A4**, Scale **Default**, **Headers and footers** band.
- Pehle ek baar **Administration > Print Test** chalayein aur sahi napne ke baad hi receipts print karein. Receipt ki copies per A4 (1 ya 2) **Administration > Settings** mein Owner ya Manager tay karta hai.

**Naya saal (Baisakh 1) par dhyan dein**

- Agar naye saal ki fees abhi set nahi hui to **Generate dues** dabane par popup likhega ki "N classes ke liye pichhle saal ki fees use hongi". Ye jaan-boojhkar aur dikhta hua hai. Sahi fees ke liye pehle **New-Year Setup** poora karwayein (dekhein: **Naya saal** wala hissa).

**Practice (pehle demo par)**

- [ ] Ek demo student ki Rs. 3,000 fee collect karke receipt print karein.
- [ ] Rs. 10,000 ka donation (Journal Receipts) aur Rs. 2,500 ka bijli bill bank se darj karein.
- [ ] Ek receipt ko wajah ke saath Reverse karein aur use Day Book mein dhoondhein.
- [ ] Aaj ka Day Book gine hue cash ke saath band karein.
- [ ] Ek class ke dues aur bills banakar sab bills print karein.
- [ ] Ek employee ki pichhle mahine ki salary Calculate, Verify aur Pay karke payslip print karein.
- [ ] Trial balance kholein: difference Rs. 0.00 aur reconciliation OK.

## Warden aur health staff ke liye: hostel, night roll call, outpass

Ek teacher tab **warden** banta hai jab Manager use kisi hostel mein jodta hai. **Health staff** wo hai jise Owner naam se chunta hai. Menu **Boarding** ke andar dikhta hai.

**Night roll call (raat ki hazri)**

1. **Boarding > Hostel > Night roll call** kholein.
2. Apna hostel chunein aur tareekh **aaj raat** rakhein.
3. **Mark all present** dabayein.
4. Jo student absent ya sick hai uski status badlein aur remark likhein.
5. **Save** dabayein.
6. Jo student approved outpass par hai ya health room mein aaram kar raha hai, uski wajah roll call mein apne aap dikhti hai.

Internet na ho to ye bhi attendance ki tarah offline chalta hai. Dhyan rakhein: 7 raat se purani night attendance offline se bhi nahi bheji ja sakti. Agar bheji jaye to **Pending Sync** mein saaf likha aata hai ki use kyun mana kiya gaya. Beete din ki galti Manager sudhar sakta hai.

**Outpass (student ka bahar jana)**

1. **Boarding > Outpass and Guardian Visits** kholein.
2. **Request** dabayein. Student, jaane ki tareekh (aaj se 60 din tak), wapsi ki tareekh, wajah (kam se kam 3 akshar) aur pickup karne wale ka naam aur phone likhein.
3. Manager ya Owner **Approve** karta hai.
4. Student jab nikle to **Mark out** dabayein. Wapas aane par **Mark returned**.
5. Agar approve hone ke baad bhi student bahar na jaye, to outpass kuch din baad apne aap expire ho jata hai. Agar student bahar jaate hue hostel chhod de, to outpass band ho jata hai aur ek chetavni dikhti hai.

**Guardian visits (abhibhavak ka aana)**

1. Isi screen par visit darj karein: aane wale ka naam, rishta, phone, maksad aur aane ka samay. Jaate waqt Left now dabayein.
2. Agar aane wala insaan guardian ke roop mein registered nahi hai, to ek **warning** dikhti hai. Use dhyan se dekhkar hi aage badhein.

**Laundry aur mess**

1. **Boarding > Mess and Laundry > Laundry** mein kapde **given** aur **returned** darj karein.
2. Mess ka menu aur plan **Boarding > Mess and Laundry** mein dekhein.

**Health Room (sirf health staff ke liye)**

1. **Boarding > Health Room > Visits** kholein.
2. Student, shikayat, temperature, dawa aur nateeja (outcome) darj karein.
3. Agar student aaram kar raha hai to **Rest in the health room** chunein. Wo raat ke roll call mein dikhta hai.
4. Health records nijee hain. Sirf Owner, Manager aur naam wale health staff dekh sakte hain, aur har baar dekhne ka record rehta hai. Bina zaroorat kisi ka record na kholein.

**Practice (pehle demo par)**

- [ ] Aaj raat ka night roll call lagayein, ek student absent rakhkar.
- [ ] Ek outpass request karein. Approve hone ke baad student ko out aur wapas mark karein.
- [ ] (Health staff) **Rest in the health room** ke saath ek visit darj karein aur use roll call mein dekhein.

## Owner aur Manager ke liye: log, settings, control

### Owner

**Naya login banana aur sambhalna** (Administration > Account Access)

1. **Administration > Account Access** kholein.
2. Naya login jodein. Ek **temporary password** sirf ek baar screen par dikhta hai. Use abhi copy karke us insaan ko dein (phir dobara nahi dikhega).
3. Wo insaan pehle login par apna naya password banayega.
4. Kisi ka password bhoola ho to uske naam ke saamne **Reset password**. Account lock ho gaya ho to **Unlock**.
5. Kisi ko hataana ho to **Deactivate**. Uski access turant band ho jati hai, chahe wo abhi login ho.
6. Kisi Owner ka phone kho jaye to dusra Owner **⋯ > Reset two-factor** karta hai. Isliye hamesha **do active Owners** rakhein, dono ki alag device par.

**Kaun kya karta hai dekhna** (Compliance > Audit Trail)

- **Compliance > Audit Trail** mein har badlav dikhta hai: kisne, kab, kya. Isme paisa, salary, roles, login, health record dekhna aur emergency (break-glass) bhi aata hai. Receipt ka har print bhi darj hota hai.

**Paise par control**

1. **Band din dobara kholna:** Day Book mein **Reopen** dabayein aur wajah likhein. Ye sirf Owner kar sakta hai.
2. **Approvals:** **Administration > Settings** mein "Owner approval" chalu karein. Phir Accountant ke reversal aur adjustments tab tak ruke rehte hain jab tak aap approve na karein.
3. **Dashboard:** aaj ka collection, cash aur banks, aur students par kitna baaki hai. Agar reconciliation fail ho ya sirf ek Owner active ho, to yahan chetavni dikhti hai.
4. **Settings:** **Administration > Settings** mein receipt ki copies per A4, session idle logout (default 60 minute) aur baaki school settings hain.

**Saal ke ant mein:** **Generation > Year-End** (Manager ke saath). Sab checks **OK** hone par hi promotions aur saal band karna chalu hota hai.

**Go-live se pehle** (Administration)

- **Cut-over** (Accountant ke saath): purane software ke opening figures milate hain.
- **Cut-over > BS 2084 calendar:** Owner official calendar se 2084 ke 12 mahino ki lambai milakar **Confirm BS 2084 month lengths** dabata hai. Ye jaanch zaroori hai, jab tak ye nahi hota calendar "provisional" rehta hai.
- **Print Test:** printer ka A4 test, aur **Parallel Run** (ek mahine tak purane software ke saath mila kar chalana).
- **Backup:** private key sirf aapke paas rahe, GitHub ya chat mein kabhi nahi.

### Manager (Principal)

Manager paise ke figures dekhta hai par entry nahi karta.

**Student ka admission**

1. **People > Students > Add** kholein. Pehle zaroori fields bharein, phir school jo optional fields use karta hai.
2. Student number permanent hota hai, baad mein nahi badalta.
3. Fee plan: **Setup > Student Fee Plans**.
4. **CSV se students jodna:** template ya `docs/samples/students-import-sample.csv` se shuru karein. Roll number ka column **mat jodein**, warna file refuse hogi. Roll numbers import ke baad **Academics > Roll Numbers** mein dein.

**Student school chhode to**

1. **Academics > Certificates > Transfer certificate** kholein.
2. Pehle baaki dues dikhte hain. Phir certificate issue karein. Student **inactive** ho jata hai.

**Classes, subjects, routine**

1. **Academics > Classes:** har section ka class teacher aur subject teachers.
2. **Academics > Subjects.**
3. **Academics > Class Routine:** agar ek teacher do jagah ek hi samay par ho to clash ka popup aata hai. Naya saal shuru hone par jab tak nayi routine copy na ho, page pichhle saal ki routine dikhata hai aur upar likha aata hai.

**Attendance aur leave**

1. Teacher sirf apne section ki aaj ki attendance lagata hai. Aap kisi bhi section ki laga sakte hain aur beete din sudhaar sakte hain.
2. **Academics > Leave Applications** mein **Approve** ya **Reject**.
3. **Communication > Events** mein holiday daalne par us din attendance band ho jati hai.

**Exam aur result (is kram se)**

1. **Academics > Exams and Tests > New exam.**
2. **Marks Setup.**
3. **Roll Numbers.**
4. Symbol numbers aur admit cards.
5. Teachers marks bharkar **Submit for verification** dabate hain.
6. **Academics > Results:** har sheet **Verify** karein.
7. **Publish.** Isse marks lock ho jate hain.
8. Marksheets print karein.

**Boarding:** hostel mein warden jodna, outpass **Approve** ya **Reject**, aur health records dekhna. Founders ke naam Manager ko kahin nahi dikhte (sirf Owner aur Accountant dekhte hain).

**Practice (pehle demo par)**

- [ ] (Owner) Two-factor ke saath login karein, dusre Owner ka two-factor reset karein.
- [ ] (Owner) Ek nakli staff ka login banayein, password reset karein, phir deactivate karein.
- [ ] (Owner) Owner approval chalu karke Accountant ka bheja reversal approve karein.
- [ ] (Owner) Ek band din wajah ke saath dobara kholein aur use Audit Trail mein dhoondhein.
- [ ] (Manager) Ek nakli student admit karein aur section ke roll numbers dein.
- [ ] (Manager) Agle hafte ka holiday daalein aur us din Attendance kholein.
- [ ] (Manager) Ek leave application approve karein.
- [ ] (Manager) Exam banayein, marks bharwaayein, result publish karein, marksheet print karein.

## Naya saal (Baisakh 1): saal ka ant aur New-Year Setup

School ka saal Baisakh 1 se Chaitra ke ant tak chalta hai. Naya saal Baisakh 1 se pehle apne aap taiyaar ho jata hai (draft ke roop mein), par aapko kuch cheezein haath se copy karni hoti hain.

**Saal khatam hone se 15 din pehle**

1. Owner, Manager aur Accountant ko upar ek **reminder banner** dikhta hai. Wo batata hai ki saal band karne se pehle kya baaki hai.
2. Reminder mein ye cheezein aati hain: Day Books, dues, salary, bills, stock, attendance, leave applications, marks, results, promotion preview, trial balance.
3. Har cheez ke saamne link hota hai. Ek ek karke sab poori karein. Banner kaam ko rokta nahi hai.

**New-Year Setup (naye saal ka copy)**

1. **Generation > New-Year Setup** kholein.
2. Do hisse dikhte hain, aur har hisse ke saamne pehle ginti dikhti hai:
    - **Fees** (Owner aur Accountant): class ki fee lines, students ke fee plan, concessions.
    - **Academic** (Owner aur Manager): har section ka class teacher, class routine, holidays.
3. Apna hissa chunkar copy dabayein aur confirm karein. Copy ke baad ek report banti hai.
4. Copy kabhi kuch overwrite nahi karta. Naye saal mein jo pehle se hai wo waisa hi rehta hai. Dobara chalane par kuch naya copy nahi hota.
5. Holidays naye saal mein draft (band) ke roop mein aati hain. Owner ya Manager har holiday ko confirm karta hai tab wo chalu hoti hai.
6. Copy ke baad **Setup > Classes and Fees** mein naye saal ki fees dekhkar jaanch lein. Zarurat ho to badlein (jaise fees badhi ho).

**Agar New-Year Setup abhi nahi hua (D-039)**

Kaam rukta nahi. Setup hone tak:

- Fees, class teacher aur routine pichhle saal se chalte hain.
- Owner, Manager aur Accountant ko har page par ek **banner** dikhta hai: "New-Year Setup for 2084 is not done yet: ...", jisme kitni classes pichhle saal ki fees par chal rahi hain aur kitne sections pichhle saal ke class teacher par, ye likha hota hai. Link se seedha New-Year Setup khulta hai.
- Jaise hi naye saal ki fees aur class teachers set hote hain, banner apne aap chala jata hai.
- Dues run karte waqt popup batata hai ki kitni classes pichhle saal ki fees use karengi. Sahi fees hone par hi dues banana behtar hai.
- Ek dhyan ki baat: agar kisi class ke liye naye saal mein sirf ek-do fee lines daali hain aur baaki heads (jaise Hostel, Transport) nahi, to us class ke liye pichhle saal ki fees nahi lagti. Dues sirf daali hui lines par banti hain. Isliye New-Year Setup se saari lines ek saath copy karein.

**Saal band karna (Year-End)**

1. **Generation > Year-End** kholein (Owner aur Manager).
2. Jab tak har check **OK** na ho, promotions aur saal band karna nahi hota.
3. Is school mein ek hi Owner close hota hai: promotions, fiscal close aur academic close ek saath.

**BS calendar**

- School ka BS calendar 2000 se 2090 tak hai. Naye saal ki tareekhein sahi dikhane ke liye Owner ko **Administration > Cut-over > BS 2084 calendar** par official calendar se mahino ki lambai milakar confirm karna hota hai.

## Internet jaye to kya karein (offline aur Pending Sync)

School ka internet kabhi kabhi jata hai. Attendance aur night roll call internet ke bina bhi chalte hain. Paise ka kaam (receipt, dues, salary) internet ke bina **nahi** hota.

**Kaise pata chalega ki internet nahi hai**

1. Upar ek gehri patti dikhti hai: **No internet. Attendance is saved on this device.**
2. Top bar mein ek chhota indicator hota hai: **Online**, **Offline**, **Syncing** ya **N pending** (kitne save abhi bhejne baaki hain).

**Offline mein kaam karna**

1. Attendance ya night roll call normal tareeke se lagayein aur **Save** dabayein.
2. Screen par **Saved on this device** dikhega. Matlab aapka kaam phone ya PC par surakshit hai, abhi server tak nahi pahuncha.
3. Dobara wahi sheet bhejne ki zaroorat nahi. Internet aate hi apne aap bhej di jati hai.

**Bhejne ki jaanch (Pending Sync)**

1. Top bar ke indicator par dabayein, **Pending Sync** khulega.
2. Yahan har rukka hua save dikhta hai. **Turant bhejne ke liye Sync now dabayein (ye tabhi chalta hai jab internet ho)**.
3. Jab list khali ho jaye, matlab sab server par pahunch gaya.
4. **Har save ka status dikhta hai: Pending, Syncing, Synced, Conflict ya Not accepted. Not accepted wale save par Try again dabayein. Synced ya Conflict wali entry ko Remove from list se hata sakte hain. Agar phir bhi na jaye to wajah padhein, wo** saaf likhi aati hai. Jaise: "This night is older than 7 days. Ask the Manager to mark it." Ya "Your other device saved a newer mark." Us waqt wajah padhkar Manager se kahein.

**Sign out karne se pehle**

1. **Sign out** dabane par agar kuch abhi bheja nahi gaya hai, to app chetavni deta hai: "Attendance not sent yet. N attendance save(s) are still on this device."
2. Pehle **Pending Sync** se bhej dein, phir sign out karein. Sign out anyway dabane par wo save aapke us hi device par rehte hain aur agle login par bhej diye jate hain.
3. Shared PC ya phone par offline attendance mat chhodein. Wo save usi device par rehte hain, kisi dusre PC se nahi bheje ja sakte.

**Do device par ek hi sheet**

- Agar ek hi teacher ek hi sheet do device par offline bhar de, to server dono ko samay ke hisaab se dekhta hai. Agar dono device alag value bhejein, to status Conflict hota hai aur Pending Sync mein likha aata hai: "Your other device saved a newer mark." Aap sheet dobara kholkar sahi value dekhein.

**Kya internet ke bina nahi hota**

- Receipt, dues, salary, reports, aur kisi ka bhi paise ka kaam. Ye server par seedha hote hain, isliye offline mein ye screens kaam nahi karti.

## Aam sawal aur samasya-hal

Pehle screen par likha hua message dhyan se padhein, wo aksar wajah aur hal dono batata hai.

| Kya dikha | Matlab | Kya karein |
| --- | --- | --- |
| Login nahi ho raha, thodi der rukne ko kaha | Kuch galat koshishen ho gayi hain | Kuch second ruk kar sahi password daalein |
| Account lock ho gaya | Bahut zyada galat koshishen | Owner **Administration > Account Access** mein **Unlock** karega |
| Password bhool gaye | - | Owner **Reset password** karega, aap temporary password se login karke naya banayein |
| **Set your own password first.** | Temporary password se login kiya hai | **Change password** par jakar apna naya password banayein (10+ characters) |
| **Your session has ended. Sign in again.** | 60 minute (school ki setting) kuch nahi kiya, ya logout ho gaya | Dobara login karein |
| **Enter the code from your authenticator app first.** | Owner ka 2FA code abhi nahi daala | **Two-factor** page par 6 digit code daalein. Phone kho gaya ho to dusra Owner **Reset two-factor** karega |
| Attendance mein section khali, ya "you can mark only your own class" | Aap us section ke class teacher set nahi hain | Manager **Academics > Classes** mein class teacher set karega. Naye saal mein New-Year Setup chalane se theek ho jata hai |
| Holiday par attendance nahi lagti | Us din Events mein holiday daali hai | Manager holiday hataye ya badle (**Communication > Events**) |
| **This night is older than 7 days. Ask the Manager to mark it.** | 7 raat se purani night attendance | Manager sudharega |
| Receipt galat ban gayi | - | Register mein **Reverse** (wajah ke saath), phir sahi receipt banayein. Delete nahi hota |
| Entry save nahi ho rahi, "day is closed" | Us din ka Day Book band hai | Sirf Owner **Reopen** kar sakta hai (wajah ke saath) |
| Dues 0 bane ya banner dikha | Naye saal ki fees abhi set nahi hui | **Generation > New-Year Setup** se fees copy karein, phir dues banayein |
| Receipt par **DUPLICATE** likha aaya | Wahi receipt dobara print hui | Normal hai. Dobara print tabhi karein jab sach mein zaroorat ho |
| Print ka size ya margin galat | Print settings galat | A4, Scale Default, Headers and footers band. Pehle **Administration > Print Test** |
| Screen ya menu dikh nahi raha | Wo aapke role ke liye nahi hai | Aap galat jagah nahi hain. Zarurat ho to Owner se role poochhein |
| Kuch bhi kaam nahi kar raha | - | Page ke upar **Report a problem** dabayein. Jawab **Support Requests** mein aayega. Bilkul band ho to maintainer ko phone karein |

**Yaad rakhne wali 5 baatein**

1. Password kisi ko na dein. Shared PC par har baar **Sign out**.
2. Paise ki entry kabhi delete nahi hoti. Galti ho to **Reverse** ya **Adjust** (wajah ke saath).
3. Internet jaye to attendance aur night roll call chalte hain. Sign out se pehle **Pending Sync** khali karein.
4. Receipt ek baar khulne par ek hi baar print karein.
5. Naya saal aaye to pehle **New-Year Setup**.
