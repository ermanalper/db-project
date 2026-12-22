#!/usr/bin/env python3
"""
MediTrack data generator for 150123002_PS3/sql/03_data.sql

    python3 tools/gen_data.py            (run from the repository root)

03_data.sql = header + tools/fixtures.sql (hand-written rows that the tests in
10_tests.sql rely on, copied unchanged) + generated rows.

Rules followed by the generated rows
  * every CHECK / FK / PK / UNIQUE of 02_tables.sql (also checked again in validate())
  * appointments sit on a real slot of the doctor's schedule, never on a leave day,
    never twice on the same slot (cancelled ones excepted), BookedAt < start
  * an examination exists only for a completed appointment and starts after check-in (BR-22)
  * payments of an invoice never exceed its patient share (BR-26)
  * invoices use the policy that is valid on the examination day and the insurer's coverage
  * patients 1-8, invoices 1-5, branch stock (1,2) (2,2) (1,7) and transfers 1-5 are
    test fixtures: generated rows never touch them, branch 2 never stocks item 7 (P5 test)
  * no generated appointment on 2026-12-22 and no unresolved past appointment (P6 test)
  * no generated insurer covers every lab test (only SGK does, V5)
The random seed is fixed, so every run produces the same file.
"""
import hashlib
import os
import random
import sys
from datetime import date, datetime, time, timedelta
from decimal import Decimal, ROUND_HALF_UP

random.seed(3055)
TODAY = date(2026, 12, 22)            # "now" of the data set
LAST_PAST = date(2026, 12, 21)        # last day with finished work
HIST_FROM = date(2026, 9, 1)          # first generated appointment day
FUTURE_TO = date(2027, 1, 29)         # last generated appointment day
DEMO_PASSWORD = 'Demo2026!'
BOOK_PAST, BOOK_FUTURE = 0.045, 0.02   # share of free slots that get booked

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
OUT = os.path.join(REPO, '150123002_PS3', 'sql', '03_data.sql')
FIXTURES = os.path.join(HERE, 'fixtures.sql')

D = Decimal
def money(x):
    return D(x).quantize(D('0.01'), rounding=ROUND_HALF_UP)

# ------------------------------------------------------------------ helpers
def ascii_tr(s):
    t = str.maketrans('çğıöşüÇĞİÖŞÜâÂ', 'cgiosuCGIOSUaA')
    return s.translate(t).lower().replace(' ', '')

def tc_no(used):
    """valid Turkish identity number (11 digits, check digits), unique"""
    while True:
        d = [random.randint(1, 9)] + [random.randint(0, 9) for _ in range(8)]
        d10 = ((d[0] + d[2] + d[4] + d[6] + d[8]) * 7 - (d[1] + d[3] + d[5] + d[7])) % 10
        d.append(d10)
        d.append(sum(d) % 10)
        s = ''.join(map(str, d))
        if s not in used:
            used.add(s)
            return s

def phone(used, prefix=None):
    while True:
        p = prefix or random.choice(['530', '532', '533', '535', '536', '537', '538', '539',
                                     '541', '542', '543', '544', '545', '546', '505', '506', '507', '551', '552', '553'])
        s = '+90' + p + ''.join(str(random.randint(0, 9)) for _ in range(10 - len(p)))
        if s not in used:
            used.add(s)
            return s

def wd(d):                      # 1 = Monday (same as the schema)
    return d.isoweekday()

def daterange(a, b):
    while a <= b:
        yield a
        a += timedelta(days=1)

def rand_dt(day, h1, h2):
    return datetime.combine(day, time(random.randint(h1, h2 - 1), random.choice([0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55])))

def weighted(pairs):
    r = random.random() * sum(w for _, w in pairs)
    for v, w in pairs:
        r -= w
        if r <= 0:
            return v
    return pairs[-1][0]

# ------------------------------------------------------------------ SQL output
def lit(v):
    if v is None:
        return 'NULL'
    if isinstance(v, bool):
        return '1' if v else '0'
    if isinstance(v, (int, Decimal)):
        return str(v)
    if isinstance(v, float):
        return repr(v)
    if isinstance(v, datetime):
        return "'" + v.strftime('%Y-%m-%dT%H:%M:%S') + "'"
    if isinstance(v, date):
        return "'" + v.isoformat() + "'"
    if isinstance(v, bytes):
        return '0x' + v.hex().upper()
    if isinstance(v, N):
        return "N'" + str(v).replace("'", "''") + "'"
    return "'" + str(v).replace("'", "''") + "'"

class N(str):
    """unicode text -> N'...'"""

out = []
def insert(table, cols, rows, identity=False, comment=None):
    if not rows:
        return
    out.append('')
    if comment:
        out.append('-- ' + comment)
    if identity:
        out.append(f'SET IDENTITY_INSERT {table} ON;')
    for i in range(0, len(rows), 500):
        chunk = rows[i:i + 500]
        out.append(f'INSERT INTO {table} ({", ".join(cols)}) VALUES')
        out.append(',\n'.join('(' + ', '.join(lit(r[c]) for c in cols) + ')' for r in chunk) + ';')
    if identity:
        out.append(f'SET IDENTITY_INSERT {table} OFF;')

# ------------------------------------------------------------------ fixture facts (must match fixtures.sql)
FIX_PATIENTS = 8
FIX_STAFF = 10
fix_identity = {'41283650971', '35627184093', '28940613755', '52318407629', '19750342861', '60482917355',
                '33861502947', '47096281533', '25174930687', '58639027419',
                '14672830955', '36519048277', '70248513693', '71593062847', '12083746599', '45930172681',
                '29461805737', '63815290475'}
used_phones = {'+905325550201', '+905335550202', '+905425550203', '+905355550204', '+905365550205',
               '+905375550206', '+905385550207', '+905395550208', '+905415550209', '+905435550210',
               '+905305550301', '+905315550302', '+905325550303', '+905335550304', '+905345550305',
               '+905355550306', '+905365550307', '+905375550308', '+902165550309',
               '+902125550401', '+902325550402', '+903125550403', '+902165550404', '+902245550405',
               '+902165550101', '+902125550102', '+902165550103'}
used_emails = {'ahmet.yilmaz@meditrack.com', 'elif.demir@meditrack.com', 'mehmet.kaya@meditrack.com',
               'ayse.celik@meditrack.com', 'fatma.koc@meditrack.com', 'emre.aydin@meditrack.com',
               'selin.yildiz@meditrack.com', 'hakan.ozturk@meditrack.com', 'derya.arslan@meditrack.com',
               'murat.sahin@meditrack.com'}

# ------------------------------------------------------------------ name pools
MALE = ['Ahmet', 'Mehmet', 'Mustafa', 'Ali', 'Hüseyin', 'Hasan', 'İbrahim', 'İsmail', 'Osman', 'Yusuf', 'Murat',
        'Ömer', 'Ramazan', 'Halil', 'Süleyman', 'Abdullah', 'Emre', 'Burak', 'Can', 'Cem', 'Deniz', 'Eren', 'Kerem',
        'Mert', 'Oğuz', 'Serkan', 'Tolga', 'Uğur', 'Volkan', 'Yasin', 'Barış', 'Kaan', 'Arda', 'Efe', 'Berk', 'Onur',
        'Furkan', 'Batuhan', 'Erkan', 'Gökhan', 'Hakan', 'Levent', 'Selim', 'Tarık', 'Umut', 'Alper', 'Erdem', 'Sinan']
FEMALE = ['Ayşe', 'Fatma', 'Emine', 'Hatice', 'Zeynep', 'Elif', 'Meryem', 'Şerife', 'Zehra', 'Sultan', 'Hanife',
          'Merve', 'Esra', 'Büşra', 'Derya', 'Ebru', 'Gamze', 'Gizem', 'Özge', 'Pınar', 'Selin', 'Seda', 'Sevgi',
          'Tuğba', 'Yasemin', 'Burcu', 'Ceren', 'Defne', 'Ece', 'İrem', 'Melis', 'Nazlı', 'Sena', 'Şule', 'Aslı',
          'Begüm', 'Cansu', 'Dilan', 'Ezgi', 'Gül', 'Hande', 'Kübra', 'Leyla', 'Nihan', 'Sibel', 'Tülin', 'Yağmur']
LAST = ['Yılmaz', 'Kaya', 'Demir', 'Şahin', 'Çelik', 'Yıldız', 'Yıldırım', 'Öztürk', 'Aydın', 'Özdemir', 'Arslan',
        'Doğan', 'Kılıç', 'Aslan', 'Çetin', 'Kara', 'Koç', 'Kurt', 'Özkan', 'Şimşek', 'Polat', 'Özcan', 'Korkmaz',
        'Çakır', 'Erdoğan', 'Yavuz', 'Can', 'Acar', 'Şen', 'Aktaş', 'Güler', 'Yalçın', 'Güneş', 'Bozkurt', 'Bulut',
        'Keskin', 'Ünal', 'Turan', 'Gül', 'Özer', 'Işık', 'Kaplan', 'Avcı', 'Sarı', 'Tekin', 'Taş', 'Köse', 'Yüksel',
        'Ateş', 'Aksoy', 'Karaca', 'Uçar', 'Tan', 'Erdem', 'Başaran', 'Altun', 'Ekinci', 'Duman', 'Sönmez', 'Kalkan']

# districts: (district, city, postal code, streets)
DISTRICTS = {
    1: [('Kadıköy', 'İstanbul', '34710', ['Moda Cad.', 'Bahariye Cad.', 'Fahrettin Kerim Gökay Cad.', 'Söğütlüçeşme Cad.']),
        ('Ataşehir', 'İstanbul', '34750', ['Atatürk Mah. Ataşehir Blv.', 'Barbaros Mah. Begonya Sk.'])],
    2: [('Beşiktaş', 'İstanbul', '34353', ['Barbaros Blv.', 'Ihlamur Yolu', 'Çırağan Cad.']),
        ('Şişli', 'İstanbul', '34381', ['Halaskargazi Cad.', 'Rumeli Cad.', 'Abide-i Hürriyet Cad.'])],
    3: [('Üsküdar', 'İstanbul', '34664', ['Hakimiyet-i Milliye Cad.', 'Selmani Pak Cad.', 'Çavuşdere Cad.']),
        ('Ümraniye', 'İstanbul', '34760', ['Alemdağ Cad.', 'Şerifali Cad.'])],
}

# ------------------------------------------------------------------ Service catalogue
SPECIALTY_CONSULT = {'Cardiology': 1, 'Pediatrics': 2, 'Dermatology': 3, 'Internal Medicine': 14,
                     'Otorhinolaryngology': 15, 'Orthopedics': 16, 'Ophthalmology': 17, 'Neurology': 18,
                     'Gynecology': 19, 'Family Medicine': 20}
NEW_SERVICES = [  # id, name, category, price
    (14, 'Internal medicine consultation', 'consultation', 1300.00),
    (15, 'ENT consultation', 'consultation', 1250.00),
    (16, 'Orthopedics consultation', 'consultation', 1400.00),
    (17, 'Ophthalmology consultation', 'consultation', 1250.00),
    (18, 'Neurology consultation', 'consultation', 1450.00),
    (19, 'Gynecology consultation', 'consultation', 1350.00),
    (20, 'Family medicine consultation', 'consultation', 900.00),
    (21, 'HbA1c', 'lab_test', 220.00),
    (22, 'ALT', 'lab_test', 120.00),
    (23, 'AST', 'lab_test', 120.00),
    (24, 'Creatinine', 'lab_test', 110.00),
    (25, 'Urea', 'lab_test', 100.00),
    (26, 'Vitamin D', 'lab_test', 380.00),
    (27, 'Vitamin B12', 'lab_test', 300.00),
    (28, 'Ferritin', 'lab_test', 260.00),
    (29, 'CRP', 'lab_test', 170.00),
    (30, 'Triglycerides', 'lab_test', 140.00),
    (31, 'White blood cell count', 'lab_test', 130.00),
    (32, 'Holter ECG (24 h)', 'procedure', 1800.00),
    (33, 'Echocardiography', 'procedure', 2200.00),
    (34, 'Thyroid ultrasound', 'procedure', 1200.00),
    (35, 'Pelvic ultrasound', 'procedure', 1300.00),
    (36, 'Carotid Doppler ultrasound', 'procedure', 1700.00),
    (37, 'Skin biopsy', 'procedure', 2400.00),
    (38, 'Cryotherapy', 'procedure', 900.00),
    (39, 'Joint injection', 'procedure', 1600.00),
    (40, 'Ingrown nail surgery', 'procedure', 2000.00),
    (41, 'Abscess drainage', 'procedure', 1500.00),
]
SERVICE_PRICE = {1: 1500, 2: 1200, 3: 1200, 4: 150, 5: 180, 6: 200, 7: 250, 8: 120, 9: 600, 10: 1400,
                 11: 1100, 12: 3000, 13: 1800}
for sid, _, _, p in NEW_SERVICES:
    SERVICE_PRICE[sid] = p
SERVICE_PRICE = {k: money(v) for k, v in SERVICE_PRICE.items()}

# lab test: id -> (sample, unit, refmin, refmax, mean, sd, decimals)
LAB = {4: ('blood', 'mg/dL', 70, 100, 96, 18, 0), 5: ('blood', 'g/dL', 11.5, 17, 13.7, 1.6, 1),
       6: ('blood', 'mg/dL', 0, 200, 192, 36, 0), 7: ('blood', 'mIU/L', 0.4, 4, 2.1, 1.1, 2),
       8: ('urine', 'pH', 4.5, 8, 6.1, 0.8, 1),
       21: ('blood', '%', 4.0, 5.6, 5.7, 0.8, 1), 22: ('blood', 'U/L', 7, 55, 30, 16, 0),
       23: ('blood', 'U/L', 8, 48, 26, 11, 0), 24: ('blood', 'mg/dL', 0.6, 1.3, 0.95, 0.25, 2),
       25: ('blood', 'mg/dL', 15, 45, 31, 9, 0), 26: ('blood', 'ng/mL', 30, 100, 26, 11, 1),
       27: ('blood', 'pg/mL', 200, 900, 390, 150, 0), 28: ('blood', 'ng/mL', 15, 200, 75, 55, 0),
       29: ('blood', 'mg/L', 0, 5, 3.2, 4.0, 1), 30: ('blood', 'mg/dL', 0, 150, 138, 60, 0),
       31: ('blood', '10^3/uL', 4, 11, 7.4, 2.2, 1)}
NEW_LAB_IDS = [s for s in LAB if s >= 21]

# procedure type: id -> (duration, room type, device type)
PROC = {9: (15, 'ecg', 'ecg'), 10: (30, 'ultrasound', 'ultrasound'), 11: (20, 'ultrasound', 'ultrasound'),
        12: (45, 'intervention', 'other'), 13: (30, 'intervention', 'other'),
        32: (30, 'ecg', 'ecg'), 33: (30, 'ultrasound', 'ultrasound'), 34: (20, 'ultrasound', 'ultrasound'),
        35: (20, 'ultrasound', 'ultrasound'), 36: (30, 'ultrasound', 'ultrasound'),
        37: (30, 'intervention', 'other'), 38: (15, 'intervention', 'other'), 39: (20, 'intervention', 'other'),
        40: (30, 'intervention', 'other'), 41: (30, 'intervention', 'other')}
NEW_PROC_IDS = [s for s in PROC if s >= 32]

# per specialty: labs [(id, prob)], procedures [(id, prob)], diagnoses, complaints
SPEC = {
    'Cardiology': dict(
        labs=[(6, .55), (4, .4), (30, .35), (24, .2), (21, .15)],
        procs=[(9, .45), (33, .18), (32, .08)],
        dx=['I10', 'I20.9', 'I25.1', 'I48', 'E78.5', 'R07.4', 'R00.2'],
        cases=[('Chest pain on exertion', 'Blood pressure 145/90, regular rhythm'),
               ('Palpitations for a week', 'Irregular pulse, no murmur'),
               ('High blood pressure at home', 'Blood pressure 160/95'),
               ('Shortness of breath when climbing stairs', 'Mild ankle edema, lungs clear'),
               ('Control visit for hypertension', 'Blood pressure 135/85 on treatment')]),
    'Pediatrics': dict(
        labs=[(5, .3), (31, .3), (29, .25), (8, .15)],
        procs=[(10, .04)],
        dx=['J06.9', 'J20.9', 'A09', 'H66.9', 'R50.9', 'J45', 'L20.9'],
        cases=[('Fever and cough for three days', 'Temperature 38.2, red throat'),
               ('Ear pain and fever', 'Bulging red ear drum'),
               ('Diarrhea and vomiting', 'Mild dehydration, soft abdomen'),
               ('Wheezing at night', 'Expiratory wheeze on both sides'),
               ('Routine growth check', 'Weight and height on the 50th percentile')]),
    'Dermatology': dict(
        labs=[(28, .1), (26, .1)],
        procs=[(12, .1), (37, .12), (38, .12), (40, .05)],
        dx=['D22.9', 'L70.0', 'L20.9', 'L72.0', 'B35.1', 'L40.0', 'B07'],
        cases=[('Changing mole on the arm', 'Asymmetric pigmented lesion, 6 mm'),
               ('Acne on the face', 'Papules and pustules on cheeks'),
               ('Itchy dry skin', 'Eczematous patches on elbows'),
               ('Wart on the finger', 'Verrucous papule, 4 mm'),
               ('Thick nail and pain', 'Ingrown nail with mild redness')]),
    'Internal Medicine': dict(
        labs=[(4, .5), (21, .35), (5, .35), (22, .3), (23, .25), (24, .3), (7, .25), (27, .2), (28, .2)],
        procs=[(10, .2), (34, .08)],
        dx=['E11.9', 'K21.9', 'D50.9', 'E03.9', 'K29.7', 'I10', 'E55.9'],
        cases=[('Fatigue and weakness for a month', 'Pale skin, no lymph nodes'),
               ('Heartburn after meals', 'Epigastric tenderness'),
               ('Thirst and frequent urination', 'Weight 92 kg, no other findings'),
               ('Abdominal pain on the right side', 'Tenderness in the right upper quadrant'),
               ('Control visit for diabetes', 'Feet normal, blood pressure 130/80')]),
    'Otorhinolaryngology': dict(
        labs=[(29, .2), (31, .2)],
        procs=[(11, .15)],
        dx=['J01.9', 'J02.9', 'H66.9', 'J30.4', 'J34.2', 'H61.2'],
        cases=[('Blocked nose and facial pain', 'Purulent discharge, sinus tenderness'),
               ('Sore throat and fever', 'Enlarged red tonsils'),
               ('Hearing loss in the left ear', 'Ear wax in the left canal'),
               ('Lump on the neck', 'Mobile node, 1 cm'),
               ('Sneezing every spring', 'Pale swollen nasal mucosa')]),
    'Orthopedics': dict(
        labs=[(29, .1), (26, .2)],
        procs=[(39, .18), (13, .04)],
        dx=['M54.5', 'M17.1', 'S93.4', 'M75.1', 'M79.6', 'M25.5'],
        cases=[('Low back pain for two weeks', 'Paravertebral muscle spasm, straight leg raise negative'),
               ('Knee pain when walking', 'Crepitation in the right knee'),
               ('Twisted ankle while running', 'Swelling over the lateral ankle'),
               ('Shoulder pain when lifting the arm', 'Painful arc between 60 and 120 degrees'),
               ('Wrist pain after a fall', 'Tenderness, normal range of motion')]),
    'Ophthalmology': dict(
        labs=[],
        procs=[],
        dx=['H52.1', 'H10.9', 'H40.1', 'H25.9', 'H04.1', 'H52.4'],
        cases=[('Blurred distance vision', 'Visual acuity 0.6 in both eyes'),
               ('Red and itchy eyes', 'Conjunctival redness, no discharge'),
               ('Routine eye pressure check', 'Eye pressure 23 mmHg'),
               ('Difficulty reading small print', 'Near vision reduced'),
               ('Dry and burning eyes', 'Short tear break-up time')]),
    'Neurology': dict(
        labs=[(27, .3), (26, .2), (7, .2)],
        procs=[(36, .12)],
        dx=['G43.9', 'R51', 'G47.0', 'M54.2', 'G56.0', 'R42'],
        cases=[('Recurring headache with nausea', 'Neurological exam normal'),
               ('Numbness in the hand at night', 'Positive Tinel sign on the wrist'),
               ('Dizziness when standing up', 'Blood pressure drop on standing'),
               ('Neck pain spreading to the arm', 'Reduced neck movement'),
               ('Difficulty falling asleep', 'No focal deficit')]),
    'Gynecology': dict(
        labs=[(5, .35), (7, .2), (28, .25), (26, .15)],
        procs=[(35, .4)],
        dx=['N94.6', 'N76.0', 'N92.0', 'E28.2', 'N95.1', 'Z01.4'],
        cases=[('Painful periods', 'Pelvic exam normal'),
               ('Irregular periods', 'No pelvic tenderness'),
               ('Routine yearly check', 'Normal findings'),
               ('Hot flashes and sleep problems', 'Blood pressure 125/80'),
               ('Vaginal discharge and itching', 'Mild inflammation')]),
    'Family Medicine': dict(
        labs=[(4, .3), (6, .25), (5, .25), (26, .2), (22, .1)],
        procs=[(41, .04), (13, .04)],
        dx=['J06.9', 'I10', 'E11.9', 'M54.5', 'K29.7', 'Z00.0'],
        cases=[('Runny nose and sore throat', 'Mild redness of the throat'),
               ('General health check', 'No abnormal findings'),
               ('Back pain after lifting', 'Muscle tenderness'),
               ('Stomach ache after meals', 'Epigastric tenderness'),
               ('Blood pressure control', 'Blood pressure 140/88')]),
}
RX = {  # diagnosis -> [(medication, dose, frequency, days)]
    'I10': [('Amlodipine', '5 mg', 'Once a day', 30), ('Ramipril', '5 mg', 'Once a day', 30)],
    'I20.9': [('Nitroglycerin', '0.4 mg', 'When needed', 30), ('Metoprolol', '50 mg', 'Twice a day', 30)],
    'I25.1': [('Aspirin', '100 mg', 'Once a day', 90), ('Atorvastatin', '40 mg', 'Once a day', 90)],
    'I48': [('Apixaban', '5 mg', 'Twice a day', 30), ('Bisoprolol', '5 mg', 'Once a day', 30)],
    'E78.5': [('Atorvastatin', '20 mg', 'Once a day', 30), ('Rosuvastatin', '10 mg', 'Once a day', 30)],
    'R07.4': [('Pantoprazole', '40 mg', 'Once a day', 14)],
    'J06.9': [('Paracetamol', '500 mg', 'Every 6 hours', 5)],
    'J20.9': [('Amoxicillin', '500 mg', 'Three times a day', 7)],
    'A09': [('Oral rehydration salts', '1 sachet', 'After each stool', 3)],
    'H66.9': [('Amoxicillin', '250 mg', 'Three times a day', 7), ('Ibuprofen syrup', '5 ml', 'Every 8 hours', 5)],
    'R50.9': [('Paracetamol syrup', '5 ml', 'Every 6 hours', 3)],
    'J45': [('Salbutamol inhaler', '2 puffs', 'When needed', 30), ('Budesonide inhaler', '200 mcg', 'Twice a day', 30)],
    'L20.9': [('Hydrocortisone cream', 'Thin layer', 'Twice a day', 10), ('Moisturizing cream', 'Thin layer', 'Twice a day', 30)],
    'L70.0': [('Adapalene gel', 'Thin layer', 'Once a day', 60)],
    'L72.0': [('Fusidic acid cream', 'Thin layer', 'Twice a day', 7)],
    'B35.1': [('Terbinafine', '250 mg', 'Once a day', 42)],
    'L40.0': [('Calcipotriol ointment', 'Thin layer', 'Once a day', 30)],
    'E11.9': [('Metformin', '1000 mg', 'Twice a day', 90)],
    'K21.9': [('Pantoprazole', '40 mg', 'Once a day', 28)],
    'D50.9': [('Ferrous sulfate', '100 mg', 'Once a day', 60)],
    'E03.9': [('Levothyroxine', '50 mcg', 'Once a day', 90)],
    'K29.7': [('Famotidine', '40 mg', 'Once a day', 14)],
    'E55.9': [('Vitamin D3', '50000 IU', 'Once a week', 56)],
    'J01.9': [('Amoxicillin-clavulanate', '1000 mg', 'Twice a day', 10), ('Nasal saline spray', '2 puffs', 'Three times a day', 10)],
    'J02.9': [('Penicillin V', '500 mg', 'Three times a day', 10)],
    'J30.4': [('Cetirizine', '10 mg', 'Once a day', 30), ('Mometasone nasal spray', '2 puffs', 'Once a day', 30)],
    'H61.2': [('Ear wax drops', '3 drops', 'Twice a day', 5)],
    'M54.5': [('Ibuprofen', '400 mg', 'Three times a day', 7), ('Thiocolchicoside', '4 mg', 'Twice a day', 5)],
    'M17.1': [('Paracetamol', '500 mg', 'Three times a day', 14)],
    'S93.4': [('Ibuprofen', '400 mg', 'Three times a day', 5)],
    'M75.1': [('Naproxen', '500 mg', 'Twice a day', 10)],
    'M79.6': [('Diclofenac gel', 'Thin layer', 'Three times a day', 10)],
    'H10.9': [('Antibiotic eye drops', '1 drop', 'Four times a day', 7)],
    'H40.1': [('Latanoprost eye drops', '1 drop', 'Once a day', 90)],
    'H04.1': [('Artificial tears', '1 drop', 'Four times a day', 30)],
    'G43.9': [('Sumatriptan', '50 mg', 'When needed', 30)],
    'R51': [('Paracetamol', '500 mg', 'When needed', 10)],
    'G47.0': [('Melatonin', '3 mg', 'Once a day', 30)],
    'M54.2': [('Ibuprofen', '400 mg', 'Twice a day', 7)],
    'G56.0': [('Wrist splint', '1 piece', 'At night', 30)],
    'N94.6': [('Mefenamic acid', '500 mg', 'Three times a day', 5)],
    'N76.0': [('Metronidazole', '500 mg', 'Twice a day', 7)],
    'N92.0': [('Tranexamic acid', '500 mg', 'Three times a day', 5)],
    'N95.1': [('Calcium and vitamin D', '1 tablet', 'Once a day', 90)],
}
CHRONIC = ['I10', 'E11', 'E78.5', 'J45', 'E03.9', 'K21.9', 'M17.1']
ALLERGIES = ['Penicillin', 'Pollen', 'Latex', 'Aspirin', 'Peanut', 'Dust mite', 'Sulfonamide', 'Ibuprofen',
             'Shellfish', 'Egg', 'Cat dander', 'Bee sting']

# ------------------------------------------------------------------ BRANCHES (15)
NEW_BRANCHES = [  # id, name, street, district, city, postal, phone area
    (4, 'Ataşehir', 'Atatürk Mah. Ataşehir Blv. 26', 'Ataşehir', 'İstanbul', '34758', '216'),
    (5, 'Şişli', 'Halaskargazi Cad. 154', 'Şişli', 'İstanbul', '34371', '212'),
    (6, 'Bakırköy', 'İstanbul Cad. 61', 'Bakırköy', 'İstanbul', '34142', '212'),
    (7, 'Beylikdüzü', 'Cumhuriyet Cad. 88', 'Beylikdüzü', 'İstanbul', '34520', '212'),
    (8, 'Maltepe', 'Bağdat Cad. 402', 'Maltepe', 'İstanbul', '34844', '216'),
    (9, 'Sarıyer', 'Büyükdere Cad. 215', 'Sarıyer', 'İstanbul', '34467', '212'),
    (10, 'Pendik', 'Ankara Cad. 47', 'Pendik', 'İstanbul', '34890', '216'),
    (11, 'Başakşehir', 'Olimpiyat Blv. 12', 'Başakşehir', 'İstanbul', '34480', '212'),
    (12, 'Çankaya', 'Tunalı Hilmi Cad. 73', 'Çankaya', 'Ankara', '06680', '312'),
    (13, 'Karşıyaka', 'Cemal Gürsel Cad. 210', 'Karşıyaka', 'İzmir', '35540', '232'),
    (14, 'Nilüfer', 'Fatih Sultan Mehmet Blv. 95', 'Nilüfer', 'Bursa', '16110', '224'),
    (15, 'Muratpaşa', 'Işıklar Cad. 31', 'Muratpaşa', 'Antalya', '07100', '242'),
]
STREETS = ['Atatürk Cad.', 'Cumhuriyet Cad.', 'İstiklal Sk.', 'Gül Sk.', 'Lale Sk.', 'Okul Sk.', 'Çamlık Sk.',
           'Yeni Mah. Pınar Sk.', 'Bahçe Sk.', 'Menekşe Sk.', 'Zambak Sk.', 'Fatih Cad.', 'Mimar Sinan Cad.',
           'Barış Sk.', 'Kardelen Sk.', 'Papatya Sk.', 'Yıldız Sk.', 'Söğüt Sk.', 'Ihlamur Sk.', 'Çınar Sk.']
for bid, name, street, dist, city, postal, area in NEW_BRANCHES:
    DISTRICTS[bid] = [(dist, city, postal, STREETS)]

branches = []
for bid, name, street, dist, city, postal, area in NEW_BRANCHES:
    branches.append(dict(BranchID=bid, Name=N(name), Street=N(street), District=N(dist), City=N(city),
                         PostalCode=postal, Phone=phone(used_phones, area + '555'),
                         ManagerStartDate=None, ManagerStaffID=None))
BRANCH_CITY = {1: 'İstanbul', 2: 'İstanbul', 3: 'İstanbul'}
for b in branches:
    BRANCH_CITY[b['BranchID']] = str(b['City'])
ALL_BRANCHES = list(range(1, 16))

# ------------------------------------------------------------------ STAFF
staff = []
staff_info = {}   # id -> dict(type, branch, specialty, active, hire)
for sid, t, b, spec in [(1, 'doctor', 1, 'Cardiology'), (2, 'doctor', 2, 'Pediatrics'), (3, 'doctor', 3, 'Dermatology'),
                        (4, 'receptionist', 1, None), (5, 'lab_technician', 1, None), (6, 'purchasing_officer', 1, None),
                        (7, 'biomedical_technician', 2, None), (8, 'clinic_manager', 1, None),
                        (9, 'clinic_manager', 2, None), (10, 'clinic_manager', 3, None)]:
    staff_info[sid] = dict(type=t, branch=b, specialty=spec, active=True, hire=date(2019, 1, 1))
next_staff = FIX_STAFF + 1
used_names = set()

def new_person(sex=None):
    sex = sex or random.choice('MF')
    while True:
        fn = random.choice(MALE if sex == 'M' else FEMALE)
        ln = random.choice(LAST)
        if (fn, ln) not in used_names:
            used_names.add((fn, ln))
            return sex, fn, ln

def staff_email(fn, ln):
    base = f'{ascii_tr(fn)}.{ascii_tr(ln)}'
    e, k = f'{base}@meditrack.com', 2
    while e in used_emails:
        e, k = f'{base}{k}@meditrack.com', k + 1
    used_emails.add(e)
    return e

def add_staff(t, branch, specialty=None, title='', hire=None, active=True):
    global next_staff
    sex, fn, ln = new_person()
    hire = hire or date(random.randint(2012, 2025), random.randint(1, 12), random.randint(1, 28))
    sid = next_staff
    next_staff += 1
    staff.append(dict(StaffID=sid, IdentityNo=tc_no(fix_identity), FirstName=N(fn), LastName=N(ln), StaffType=N(t),
                      Specialty=N(specialty) if specialty else None, Title=N(title), Email=staff_email(fn, ln),
                      HireDate=hire, IsActive=active, BranchID=branch))
    staff_info[sid] = dict(type=t, branch=branch, specialty=specialty, active=active, hire=hire)
    return sid

TITLES = [('Prof. Dr.', 1), ('Doç. Dr.', 2), ('Uzm. Dr.', 5), ('Dr.', 2)]
def add_doctor(branch, specialty, hire=None):
    t = weighted(TITLES)
    if specialty == 'Family Medicine' and t in ('Prof. Dr.', 'Doç. Dr.'):
        t = 'Dr.'
    return add_staff('doctor', branch, specialty, t, hire)

doctor_plan = {1: [], 2: [], 3: []}
spec_cycle = ['Internal Medicine', 'Pediatrics', 'Cardiology', 'Family Medicine', 'Gynecology', 'Orthopedics',
              'Dermatology', 'Otorhinolaryngology', 'Ophthalmology', 'Neurology']
for i, (bid, *_rest) in enumerate(NEW_BRANCHES):
    doctor_plan[bid] = [spec_cycle[i % len(spec_cycle)]]

new_doctors = []
for bid in ALL_BRANCHES:
    for spec in doctor_plan[bid]:
        hire = date(2026, 9, 1) if bid == 5 else None   # one new hire
        new_doctors.append(add_doctor(bid, spec, hire))
receptionists = {1: [4]}
lab_techs = {1: [5]}
managers = {1: 8, 2: 9, 3: 10}
for bid in ALL_BRANCHES:
    if bid != 1:
        receptionists[bid] = [add_staff('receptionist', bid)]
    if bid in (2, 3):
        lab_techs[bid] = [add_staff('lab_technician', bid)]
    if bid > 3:
        managers[bid] = add_staff('clinic_manager', bid, hire=date(random.randint(2015, 2023), random.randint(1, 12), 1))
purchasing = [6, add_staff('purchasing_officer', 12)]
biomed = [7, add_staff('biomedical_technician', 8)]
# two people who left (soft-deleted, kept for history)
add_staff('receptionist', 4, hire=date(2021, 3, 15), active=False)
add_staff('lab_technician', 6, hire=date(2020, 6, 1), active=False)

for b in branches:
    m = managers[b['BranchID']]
    b['ManagerStaffID'] = m
    b['ManagerStartDate'] = max(staff_info[m]['hire'], date(2023, 1, 2)) + timedelta(days=random.randint(0, 300))

DOCTORS = [s for s, v in staff_info.items() if v['type'] == 'doctor']

staff_phones = [dict(Phone=phone(used_phones), StaffID=s['StaffID']) for s in staff]

# leaves of the new doctors (and some other staff)
leaves = []
leave_days = {}   # doctor -> set of dates
FIX_LEAVES = [(date(2026, 7, 6), 1, date(2026, 7, 17)), (date(2026, 8, 3), 2, date(2026, 8, 14)),
              (date(2026, 10, 12), 3, date(2026, 10, 14)), (date(2026, 11, 9), 4, date(2026, 11, 10)),
              (date(2026, 12, 28), 2, date(2027, 1, 1))]
for a, sid, b in FIX_LEAVES:
    leave_days.setdefault(sid, set()).update(daterange(a, b))
for sid in [s['StaffID'] for s in staff]:
    if not staff_info[sid]['active']:
        continue
    k = 1 if staff_info[sid]['type'] == 'doctor' else 0
    starts = set()
    for _ in range(k):
        reason = weighted([('annual', 5), ('congress', 2), ('sick', 2), ('other', 1)])
        length = {'annual': random.randint(5, 10), 'congress': random.randint(2, 4), 'sick': random.randint(1, 3),
                  'other': 1}[reason]
        for _try in range(20):
            st = date(2026, 6, 1) + timedelta(days=random.randint(0, 235))
            en = st + timedelta(days=length - 1)
            days = set(daterange(st, en))
            if st in starts or days & leave_days.get(sid, set()):
                continue
            starts.add(st)
            leaves.append(dict(StartDate=st, StaffID=sid, EndDate=en, Reason=reason))
            leave_days.setdefault(sid, set()).update(days)
            break

# ------------------------------------------------------------------ ROOMS and DEVICES
rooms = []
room_types = {(1, '1-01'): 'consultation', (1, '1-02'): 'ecg', (1, '1-03'): 'laboratory',
              (2, '1-01'): 'consultation', (2, '1-02'): 'laboratory', (2, '2-01'): 'ultrasound',
              (3, '1-01'): 'consultation', (3, '1-02'): 'intervention', (3, '2-01'): 'ultrasound', (3, '0-01'): 'storage'}
extra_rooms = {1: [('2-01', 'ultrasound', 2), ('2-02', 'intervention', 2)],
               2: [('1-03', 'ecg', 1), ('2-02', 'intervention', 2)],
               3: [('1-03', 'ecg', 1)]}
std_rooms = [('1-01', 'consultation', 1), ('1-02', 'ecg', 1), ('2-01', 'ultrasound', 2), ('2-02', 'intervention', 2)]
for bid in ALL_BRANCHES:
    for no, rt, fl in (extra_rooms[bid] if bid <= 3 else std_rooms):
        rooms.append(dict(RoomNo=no, BranchID=bid, RoomType=rt, Floor=fl))
        room_types[(bid, no)] = rt

def room_of(bid, rt):
    return [no for (b, no), t in room_types.items() if b == bid and t == rt]

MODELS = {'ecg': [('PageWriter TC50', 'Philips'), ('MAC 2000', 'GE HealthCare'), ('CardioTouch 3000', 'Bionet')],
          'ultrasound': [('LOGIQ P9', 'GE HealthCare'), ('DC-70', 'Mindray'), ('Affiniti 50', 'Philips'), ('RS85', 'Samsung Medison')],
          'other': [('VIO 3', 'Erbe'), ('ForceTriad', 'Medtronic'), ('Surgitron', 'Ellman')],
          'analyzer': [('BS-240', 'Mindray'), ('Cobas c 311', 'Roche'), ('Architect c4000', 'Abbott')],
          'centrifuge': [('EBA 200', 'Hettich'), ('SL 8', 'Thermo Fisher'), ('5702', 'Eppendorf')]}
PREFIX = {'ecg': 'ECG', 'ultrasound': 'US', 'other': 'EL', 'analyzer': 'AN', 'centrifuge': 'CF'}
devices = []
device_info = {1: dict(type='ecg', branch=1, room='1-02', down=None), 2: dict(type='ultrasound', branch=2, room='2-01', down=None),
               3: dict(type='ultrasound', branch=3, room='2-01', down=None), 4: dict(type='analyzer', branch=1, room='1-03', down=None),
               5: dict(type='centrifuge', branch=2, room='1-02', down=date(2026, 12, 14)),
               6: dict(type='other', branch=3, room='1-02', down=None), 7: dict(type='ecg', branch=None, room=None, down=date(2015, 1, 1))}
serials = {'ECG-2023-0417', 'US-2022-1180', 'US-2024-0032', 'AN-2023-0655', 'CF-2021-0291', 'EL-2024-0108', 'ECG-2015-0073'}
next_dev = 8
def add_device(dtype, bid, room, status='active', down=None, bought=None):
    global next_dev
    model, maker = random.choice(MODELS[dtype])
    bought = bought or date(random.randint(2018, 2025), random.randint(1, 12), random.randint(1, 28))
    while True:
        sn = f'{PREFIX[dtype]}-{bought.year}-{random.randint(100, 9999):04d}'
        if sn not in serials:
            serials.add(sn)
            break
    did = next_dev
    next_dev += 1
    warranty = bought.replace(year=bought.year + random.choice([2, 3])) if random.random() < .9 else None
    devices.append(dict(DeviceID=did, SerialNo=N(sn), DeviceType=dtype, Model=N(model), Manufacturer=N(maker),
                        PurchaseDate=bought, WarrantyEnd=warranty, Status=status, BranchID=bid, RoomNo=room))
    device_info[did] = dict(type=dtype, branch=bid, room=room, down=down)
    return did

need = {1: [('ultrasound', 'ultrasound'), ('other', 'intervention')],
        2: [('ecg', 'ecg'), ('other', 'intervention')],
        3: [('ecg', 'ecg')]}
for bid in ALL_BRANCHES:
    plan = need[bid] if bid <= 3 else [('ecg', 'ecg'), ('ultrasound', 'ultrasound'), ('other', 'intervention')]
    for dtype, rt in plan:
        add_device(dtype, bid, room_of(bid, rt)[0])
# devices that are not working now
broken = [d for d in devices if d['BranchID'] in (6, 9, 13) and d['DeviceType'] in ('ultrasound', 'ecg', 'centrifuge')][:3]
for d, (st, dd) in zip(broken, [('under_maintenance', date(2026, 12, 9)), ('faulty', date(2026, 12, 16)),
                                ('under_maintenance', date(2026, 12, 18))]):
    d['Status'] = st
    device_info[d['DeviceID']]['down'] = dd
for _ in range(3):   # retired, not placed in a room
    add_device(random.choice(['ecg', 'ultrasound', 'centrifuge']), None, None, 'retired', date(2014, 1, 1),
               date(random.randint(2010, 2015), random.randint(1, 12), 15))

maint = []
mkeys = set()
for did, info in device_info.items():
    if did <= 7:
        continue
    d0 = next(d for d in devices if d['DeviceID'] == did)
    if d0['Status'] == 'retired':
        continue
    plans = [('preventive', date(2026, random.randint(2, 10), random.randint(1, 28)))]
    if info['type'] == 'ultrasound' and random.random() < .3:
        plans.append(('calibration', date(2026, random.randint(1, 11), random.randint(1, 28))))
    if random.random() < .1:
        plans.append(('fault_repair', date(2026, random.randint(1, 11), random.randint(1, 28))))
    for typ, sd in plans:
        if sd < d0['PurchaseDate'] or (typ, sd, did) in mkeys:
            continue
        if info['down'] and sd >= info['down'] - timedelta(days=5):
            continue
        mkeys.add((typ, sd, did))
        maint.append(dict(MaintenanceType=typ, ScheduledDate=sd, DeviceID=did,
                          CompletedDate=sd + timedelta(days=random.choice([0, 0, 1, 1, 2, 4])),
                          Description=N({'preventive': 'Yearly safety and performance check',
                                         'calibration': 'Calibration with reference set',
                                         'fault_repair': 'Fault repaired, part replaced'}[typ])))
    if info['down']:
        typ = 'fault_repair' if d0['Status'] == 'faulty' else 'preventive'
        maint.append(dict(MaintenanceType=typ, ScheduledDate=info['down'], DeviceID=did, CompletedDate=None,
                          Description=N('Device stopped, waiting for spare part' if typ == 'fault_repair'
                                        else 'Planned service, device out of use')))
        mkeys.add((typ, info['down'], did))

def device_for(bid, dtype, day):
    c = [d for d, i in device_info.items() if i['branch'] == bid and i['type'] == dtype
         and (i['down'] is None or day < i['down'])]
    return random.choice(c) if c else None

# ------------------------------------------------------------------ SCHEDULES
schedules = []
sched_info = {1: (1, 1, time(9), time(12), 20, date(2026, 1, 1), None, 1),
              2: (1, 3, time(13), time(17), 20, date(2026, 1, 1), None, 1),
              3: (2, 2, time(9), time(13), 15, date(2026, 1, 1), None, 2),
              4: (2, 4, time(9), time(13), 15, date(2026, 1, 1), None, 2),
              5: (3, 5, time(10), time(16), 30, date(2026, 1, 1), None, 3),
              6: (3, 1, time(13), time(17), 30, date(2026, 1, 1), date(2026, 12, 31), 3)}
next_sched = 7
BLOCKS = [(time(9), time(12)), (time(9), time(13)), (time(13), time(17)), (time(14), time(18)), (time(10), time(14))]
for did in new_doctors:
    info = staff_info[did]
    days = random.sample([1, 2, 3, 4, 5], 2)
    slot = {'Pediatrics': 15, 'Family Medicine': 15, 'Ophthalmology': 15, 'Cardiology': 20, 'Internal Medicine': 20,
            'Neurology': 30, 'Gynecology': 20, 'Dermatology': 20, 'Orthopedics': 20, 'Otorhinolaryngology': 15}[info['specialty']]
    vfrom = max(date(2026, 1, 1), info['hire'])
    for w in days:
        st, en = random.choice(BLOCKS)
        sched_info[next_sched] = (did, w, st, en, slot, vfrom, None, info['branch'])
        next_sched += 1
    if random.random() < .15:   # one block was changed in autumn: old one ends, new one starts
        last = next_sched - 1
        d_, w, st, en, sl, vf, _, b = sched_info[last]
        sched_info[last] = (d_, w, st, en, sl, vf, date(2026, 9, 30), b)
        nw = random.choice([x for x in [1, 2, 3, 4, 5] if x not in days])
        sched_info[next_sched] = (d_, nw, st, en, sl, date(2026, 10, 1), None, b)
        next_sched += 1
for sid, (doc, w, st, en, sl, vf, vt, b) in sched_info.items():
    if sid > 6:
        schedules.append(dict(ScheduleID=sid, WeekDay=w, StartTime=st.strftime('%H:%M'), EndTime=en.strftime('%H:%M'),
                              SlotMinutes=sl, ValidFrom=vf, ValidTo=vt, StaffID=doc, BranchID=b))

# ------------------------------------------------------------------ PATIENTS
patients = []
pinfo = {}
next_pat = FIX_PATIENTS + 1
used_pemails = set()
BLOOD = [('0+', 30), ('A+', 34), ('B+', 15), ('AB+', 7), ('0-', 4), ('A-', 5), ('B-', 2), ('AB-', 1), (None, 12)]
for _ in range(60):
    home = weighted([(b, 3 if b <= 3 else 2) for b in ALL_BRANCHES])
    kid = random.random() < .2
    age = random.randint(0, 17) if kid else int(min(92, max(18, random.gauss(46, 17))))
    bd = TODAY - timedelta(days=age * 365 + random.randint(0, 364))
    sex, fn, ln = new_person()
    dist, city, postal, streets = random.choice(DISTRICTS[home])
    email = None
    if age >= 18 and random.random() < .7:
        base = f'{ascii_tr(fn)}.{ascii_tr(ln)}'
        email, k = f'{base}@example.com', 2
        while email in used_pemails:
            email, k = f'{base}{k}@example.com', k + 1
        used_pemails.add(email)
    reg = datetime.combine(date(2023, 1, 2) + timedelta(days=random.randint(0, 1250)), time(random.randint(8, 18), random.randint(0, 59)))
    if reg.date() > date(2026, 12, 15):
        reg = reg.replace(year=2025)
    if bd > reg.date():
        reg = datetime.combine(bd + timedelta(days=random.randint(1, 60)), time(10, 0))
    pid = next_pat
    next_pat += 1
    patients.append(dict(PatientID=pid, IdentityNo=tc_no(fix_identity), FirstName=N(fn), LastName=N(ln), BirthDate=bd,
                         Sex=sex, Email=email, Street=N(f'{random.choice(streets)} {random.randint(1, 180)}'),
                         District=N(dist), City=N(city), PostalCode=postal, BloodType=weighted(BLOOD), RegisteredAt=reg))
    pinfo[pid] = dict(sex=sex, birth=bd, home=home, reg=reg, city=city)

def age_on(pid, d):
    b = pinfo[pid]['birth']
    return d.year - b.year - ((d.month, d.day) < (b.month, b.day))

patient_phones, allergies, chronic = [], [], []
for p in patients:
    pid = p['PatientID']
    patient_phones.append(dict(Phone=phone(used_phones), PatientID=pid))
    if random.random() < .1:
        area = {'İstanbul': random.choice(['212', '216']), 'Ankara': '312', 'İzmir': '232', 'Bursa': '224', 'Antalya': '242'}[pinfo[pid]['city']]
        patient_phones.append(dict(Phone=phone(used_phones, area), PatientID=pid))
    if random.random() < .15:
        for a in random.sample(ALLERGIES, random.choice([1, 1, 2])):
            allergies.append(dict(Allergy=N(a), PatientID=pid))
    if age_on(pid, TODAY) >= 35 and random.random() < .25:
        for c in random.sample(CHRONIC, random.choice([1, 1, 2])):
            chronic.append(dict(DiagnosisCode=c, PatientID=pid))

# ------------------------------------------------------------------ INSURANCE
NEW_INSURERS = [(6, 'Ufuk Sigorta', 'UFK'), (7, 'Kuzey Hayat Sigorta', 'KZY'), (8, 'Liman Sigorta', 'LMN'),
                (9, 'Defne Sağlık Sigorta', 'DFN'), (10, 'Toros Sigorta', 'TRS'), (11, 'Kartal Sigorta', 'KRT'),
                (12, 'Mavi Kalkan Sigorta', 'MVK'), (13, 'Pusula Sağlık', 'PSL'), (14, 'Yakamoz Sigorta', 'YKM'),
                (15, 'Ilgaz Sigorta', 'ILG')]
insurers = [dict(CompanyID=c, Name=N(n), Type='private') for c, n, _ in NEW_INSURERS]
INS_CODE = {2: 'MRM', 3: 'BGZ', 4: 'ANK', 5: 'CNR'}
INS_CODE.update({c: code for c, _, code in NEW_INSURERS})
PRIVATE = list(range(2, 16))

coverage = []
cov = {1: {1: 80, 4: 90, 5: 90, 6: 90, 7: 90, 8: 90, 9: 80}, 2: {2: 70, 5: 60, 10: 50}, 3: {3: 50, 12: 60}}
def add_cov(c, s, pct):
    if s not in cov.setdefault(c, {}):
        cov[c][s] = pct
        coverage.append(dict(CompanyID=c, ServiceID=s, CoveragePercent=pct))
# SGK: every lab test (V5), consultations and most procedures
for s in [2, 3] + list(range(14, 21)):
    add_cov(1, s, 80)
for s in NEW_LAB_IDS:
    add_cov(1, s, 90)
for s in [10, 11, 13, 32, 33, 34, 35, 36, 39, 41]:
    add_cov(1, s, 75)
LAB_ALL = [4, 5, 6, 7, 8] + NEW_LAB_IDS
CONSULTS = [1, 2, 3] + list(range(14, 21))
PROCS_ALL = list(PROC)
for c in PRIVATE:
    for s in random.sample(CONSULTS, random.randint(6, 9)):
        add_cov(c, s, random.choice([50, 60, 70, 80, 90]))
    for s in random.sample(LAB_ALL, random.randint(2, 4)):   # never all lab tests
        add_cov(c, s, random.choice([40, 50, 60, 70]))
    for s in random.sample(PROCS_ALL, random.randint(2, 3)):
        add_cov(c, s, random.choice([40, 50, 60, 70, 80]))

policies = []
pol = {}         # pid -> [(company, from, to)]
used_policy = {'SGK-100245', 'SGK-100871', 'MRM-2026-0418', 'BGZ-2026-1133', 'MRM-2025-0902'}
def policy_no(prefix):
    while True:
        s = prefix + str(random.randint(1000, 9999)) if prefix[-1] == '-' and prefix.count('-') == 2 else prefix + str(random.randint(100000, 999999))
        if s not in used_policy:
            used_policy.add(s)
            return s
for p in patients:
    pid = p['PatientID']
    r = random.random()
    if r < .78:
        policies.append(dict(PatientID=pid, CompanyID=1, PolicyNo=policy_no('SGK-'), ValidFrom=date(2026, 1, 1), ValidTo=date(2026, 12, 31)))
        pol.setdefault(pid, []).append((1, date(2026, 1, 1), date(2026, 12, 31)))
    if r > .55:
        c = random.choice(PRIVATE)
        vf = date(2025, 7, 1) + timedelta(days=random.randint(0, 450))
        vt = vf.replace(year=vf.year + 1) - timedelta(days=1)
        policies.append(dict(PatientID=pid, CompanyID=c, PolicyNo=policy_no(f'{INS_CODE[c]}-{vf.year}-'), ValidFrom=vf, ValidTo=vt))
        pol.setdefault(pid, []).append((c, vf, vt))

def insurer_on(pid, d, consult):
    """policy valid on day d; a private policy is used only if it covers this consultation"""
    ok = [c for c, a, b in pol.get(pid, []) if a <= d <= b]
    priv = [c for c in ok if c != 1 and consult in cov.get(c, {})]
    return priv[0] if priv else (1 if 1 in ok else (ok[0] if ok else None))

# ------------------------------------------------------------------ ITEMS, SUPPLIERS
ITEMS = [  # name, category, unit, cost
    ('Nitrile glove S', 'glove', 'box', 115), ('Nitrile glove L', 'glove', 'box', 125), ('Latex glove M', 'glove', 'box', 95),
    ('Sterile surgical glove 7.5', 'glove', 'box', 340), ('Syringe 2 ml', 'syringe', 'piece', 3.2),
    ('Syringe 10 ml', 'syringe', 'piece', 5.8), ('Insulin syringe 1 ml', 'syringe', 'piece', 2.9),
    ('Needle 21G', 'other', 'piece', 0.9), ('IV cannula 20G', 'other', 'piece', 7.5), ('Urine sample cup', 'other', 'piece', 2.4),
    ('EDTA tube', 'other', 'piece', 4.8), ('Serum gel tube', 'other', 'piece', 5.6), ('Alcohol swab', 'other', 'box', 45),
    ('Povidone iodine 100 ml', 'other', 'piece', 38), ('Medical tape', 'dressing', 'piece', 18), ('Elastic bandage', 'dressing', 'piece', 22),
    ('Adhesive plaster', 'dressing', 'box', 60), ('Wound dressing 10x10', 'dressing', 'piece', 9.5), ('Cotton roll', 'dressing', 'piece', 30),
    ('HbA1c test kit', 'test_kit', 'piece', 48), ('CRP rapid test', 'test_kit', 'piece', 35), ('Strep A rapid test', 'test_kit', 'piece', 42),
    ('Pregnancy test', 'test_kit', 'piece', 12), ('Urine strip', 'test_kit', 'box', 210), ('Vitamin D reagent', 'test_kit', 'piece', 95),
    ('Liver panel reagent', 'test_kit', 'piece', 65), ('Kidney panel reagent', 'test_kit', 'piece', 60), ('Lipid panel reagent', 'test_kit', 'piece', 55),
    ('Ultrasound probe cover', 'other', 'piece', 6), ('Ultrasound gel 5 l', 'gel', 'ml', 0.25), ('ECG gel 250 ml', 'gel', 'ml', 0.35),
    ('Lubricant gel', 'gel', 'ml', 0.4), ('Holter electrode set', 'other', 'piece', 28), ('ECG paper roll', 'other', 'piece', 55),
    ('Scalpel blade no.15', 'other', 'piece', 4.5), ('Biopsy punch 4 mm', 'other', 'piece', 38), ('Liquid nitrogen', 'other', 'ml', 0.6),
    ('Local anesthetic 2 ml', 'other', 'piece', 14), ('Corticosteroid ampoule', 'other', 'piece', 26), ('Hyaluronic acid syringe', 'syringe', 'piece', 620),
    ('Surgical mask', 'other', 'box', 75), ('FFP2 mask', 'other', 'box', 260), ('Face shield', 'other', 'piece', 18),
    ('Disposable gown', 'other', 'piece', 16), ('Examination bed paper', 'other', 'piece', 85), ('Hand sanitizer 1 l', 'other', 'piece', 95),
    ('Tongue depressor', 'other', 'box', 40), ('Otoscope tip', 'other', 'box', 70), ('Specimen bag', 'other', 'box', 55),
    ('Sharps container', 'other', 'piece', 48)]
items = []
item_cost = {1: 120, 2: 4.5, 3: 6, 4: 25, 5: 0.3, 6: 3, 7: 5, 8: 85}
item_unit = {1: 'box', 2: 'piece', 3: 'piece', 4: 'piece', 5: 'ml', 6: 'piece', 7: 'piece', 8: 'piece'}
item_name = {1: 'Nitrile glove M', 2: 'Syringe 5 ml', 3: 'Blood collection tube', 4: 'Glucose test kit', 5: 'Ultrasound gel',
             6: 'Sterile gauze', 7: 'ECG electrode', 8: 'Suture set'}
for i, (n, cat, unit, cost) in enumerate(ITEMS, start=9):
    items.append(dict(ItemID=i, Name=N(n), Category=cat, Unit=N(unit), UnitCost=money(cost)))
    item_cost[i], item_unit[i], item_name[i] = cost, unit, n
ITEM_IDS = list(item_cost)
ITEM_BY_NAME = {v: k for k, v in item_name.items()}

service_items = []
si_have = {(4, 2), (4, 4), (5, 2), (5, 3), (6, 3), (9, 7), (10, 5), (12, 1), (12, 6), (12, 8)}
def add_si(s, item, q):
    i = ITEM_BY_NAME[item]
    if (s, i) not in si_have:
        si_have.add((s, i))
        service_items.append(dict(ServiceID=s, ItemID=i, QuantityPerUse=D(str(q))))
for s in [7, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30]:
    add_si(s, 'Serum gel tube', 1); add_si(s, 'Needle 21G', 1); add_si(s, 'Alcohol swab', 0.01)
add_si(31, 'EDTA tube', 1); add_si(31, 'Needle 21G', 1); add_si(5, 'EDTA tube', 1)
add_si(8, 'Urine sample cup', 1); add_si(8, 'Urine strip', 0.02)
add_si(21, 'HbA1c test kit', 1); add_si(26, 'Vitamin D reagent', 1); add_si(22, 'Liver panel reagent', 1)
add_si(24, 'Kidney panel reagent', 1); add_si(30, 'Lipid panel reagent', 1)
add_si(9, 'ECG paper roll', 0.02); add_si(32, 'Holter electrode set', 1); add_si(32, 'ECG electrode', 5)
for s in [11, 33, 34, 35, 36]:
    add_si(s, 'Ultrasound gel 5 l', 25); add_si(s, 'Ultrasound probe cover', 1)
add_si(10, 'Ultrasound probe cover', 1)
add_si(13, 'Suture set', 1); add_si(13, 'Local anesthetic 2 ml', 1); add_si(13, 'Sterile gauze', 4)
add_si(37, 'Biopsy punch 4 mm', 1); add_si(37, 'Local anesthetic 2 ml', 1); add_si(37, 'Specimen bag', 0.01)
add_si(38, 'Liquid nitrogen', 50); add_si(38, 'Nitrile glove M', 0.02)
add_si(39, 'Corticosteroid ampoule', 1); add_si(39, 'Syringe 5 ml', 1); add_si(39, 'Local anesthetic 2 ml', 1)
add_si(40, 'Scalpel blade no.15', 1); add_si(40, 'Local anesthetic 2 ml', 1); add_si(40, 'Wound dressing 10x10', 2)
add_si(41, 'Scalpel blade no.15', 1); add_si(41, 'Sterile gauze', 6); add_si(41, 'Povidone iodine 100 ml', 0.1)
add_si(12, 'Scalpel blade no.15', 1)

SUP_A = ['Akdeniz', 'Başkent', 'Hilal', 'Kuzey', 'Marmara', 'Toros', 'Uludağ', 'Kapadokya', 'Ege', 'Karadeniz', 'Fırat',
         'Dicle', 'Erciyes', 'Ilgaz', 'Kaçkar', 'Palandöken', 'Bozdağ', 'Yıldız', 'Atlas', 'Mavi', 'Beyaz', 'Kartal',
         'Simya', 'Pusula', 'Liman', 'Vadi', 'Zirve', 'Ufuk', 'Anka', 'Sedef']
SUP_B = ['Medikal', 'Tıbbi Malzeme', 'Sağlık Ürünleri', 'Laboratuvar Sistemleri', 'Medikal Ticaret', 'Sarf Malzemeleri',
         'Hastane Ürünleri', 'Medikal Dağıtım']
SUP_CITY = [('Şişli', 'İstanbul', '34384'), ('Ümraniye', 'İstanbul', '34776'), ('İkitelli', 'İstanbul', '34490'),
            ('Yenimahalle', 'Ankara', '06374'), ('Ostim', 'Ankara', '06370'), ('Bornova', 'İzmir', '35100'),
            ('Nilüfer', 'Bursa', '16140'), ('Kepez', 'Antalya', '07090'), ('Gebze', 'Kocaeli', '41400'),
            ('Selçuklu', 'Konya', '42250'), ('Şehitkamil', 'Gaziantep', '27560')]
suppliers, supplier_phones = [], []
used_tax = {'3810456721', '4726091835', '2950817364', '6143280759', '7302695148'}
used_sup_names = {'Anadolu Medikal', 'Ege Sağlık Ürünleri', 'Delta Laboratuvar', 'Boğaziçi Sarf', 'Cerrahi Destek'}
for sid in range(6, 56):
    while True:
        name = f'{random.choice(SUP_A)} {random.choice(SUP_B)}'
        if name not in used_sup_names:
            used_sup_names.add(name)
            break
    while True:
        tax = str(random.randint(1000000000, 9999999999))
        if tax not in used_tax:
            used_tax.add(tax)
            break
    dist, city, postal = random.choice(SUP_CITY)
    first = ascii_tr(name.split()[0])
    email = None if random.random() < .15 else f'{random.choice(["siparis", "satis", "info"])}@{first}{sid}.example.com'
    suppliers.append(dict(SupplierID=sid, Name=N(name), TaxNo=tax, Email=email,
                          Street=N(f'{random.choice(["Sanayi Cad.", "Organize Sanayi 3. Cad.", "Ticaret Merkezi Blok", "Atatürk Blv."])} {random.randint(1, 120)}'),
                          District=N(dist), City=N(city), PostalCode=postal))
    area = {'İstanbul': '212', 'Ankara': '312', 'İzmir': '232', 'Bursa': '224', 'Antalya': '242', 'Kocaeli': '262',
            'Konya': '332', 'Gaziantep': '342'}[city]
    supplier_phones.append(dict(Phone=phone(used_phones, area + '5'), SupplierID=sid))
    if random.random() < .3:
        supplier_phones.append(dict(Phone=phone(used_phones), SupplierID=sid))
SUPPLIERS = list(range(1, 56))

supplier_items = []
sup_item = {(1, 1): (118, 3), (4, 1): (125, 1), (1, 2): (4.5, 2), (3, 2): (4.2, 5), (1, 7): (5.2, 3), (2, 7): (4.8, 7),
            (3, 4): (24, 7), (2, 5): (0.28, 7), (5, 8): (82, 10)}
new_sups = list(range(6, 56))
random.shuffle(new_sups)
sup_iter = iter(new_sups * 10)
for i in ITEM_IDS:
    if i in (1, 2, 7):            # V2 test: keep the two suppliers of these items
        continue
    for _ in range(random.choice([1, 1, 2])):
        s = next(sup_iter)
        if (s, i) in sup_item:
            continue
        price = money(D(str(item_cost[i])) * D(str(random.uniform(.85, 1.15))))
        if price <= 0:
            price = D('0.01')
        lead = random.choice([1, 2, 3, 3, 5, 7, 7, 10, 14])
        sup_item[(s, i)] = (price, lead)
        supplier_items.append(dict(SupplierID=s, ItemID=i, UnitPrice=price, LeadTimeDays=lead))
items_of_supplier = {}
for (s, i), v in sup_item.items():
    items_of_supplier.setdefault(s, []).append(i)

# ------------------------------------------------------------------ BRANCH STOCK
branch_stock = []
stock = {(1, 2), (1, 3), (1, 4), (1, 7), (2, 2), (2, 3), (2, 5), (3, 1), (3, 6), (3, 8)}
stock_items = {b: set() for b in ALL_BRANCHES}
for b, i in stock:
    stock_items[b].add(i)
for b in ALL_BRANCHES:
    for i in random.sample(ITEM_IDS, random.randint(6, 9)):
        if (b, i) in stock or (b, i) == (2, 7):      # P5 test: branch 2 must not stock item 7
            continue
        unit = item_unit[i]
        crit = {'box': random.choice([5, 10, 15, 20]), 'piece': random.choice([50, 100, 150, 200, 300]),
                'ml': random.choice([2000, 5000, 10000])}[unit]
        qty = crit * random.uniform(.3, .95) if random.random() < .12 else crit * random.uniform(1.1, 5)
        branch_stock.append(dict(BranchID=b, ItemID=i, QuantityOnHand=money(round(qty)), CriticalLevel=money(crit)))
        stock.add((b, i))
        stock_items[b].add(i)

# ------------------------------------------------------------------ PURCHASE ORDERS
purchase_orders, po_lines = [], []
next_po = 6
for _ in range(40):
    b = random.choice(ALL_BRANCHES)
    s = random.choice([x for x in SUPPLIERS if x in items_of_supplier])
    od = date(2026, 1, 5) + timedelta(days=random.randint(0, 349))
    its = random.sample(items_of_supplier[s], min(len(items_of_supplier[s]), random.choice([1, 1, 2, 2, 3, 4])))
    lead = max(sup_item[(s, i)][1] for i in its)
    exp = od + timedelta(days=lead)
    if od <= date(2026, 11, 30):
        st = weighted([('received', 80), ('partially_received', 7), ('cancelled', 8), ('sent', 2), ('draft', 3)])
    else:
        st = weighted([('received', 25), ('partially_received', 15), ('sent', 40), ('draft', 12), ('cancelled', 8)])
    late = weighted([(-1, 2), (0, 10), (1, 3), (3, 2), (6, 1)])
    recv_day = exp + timedelta(days=late)
    if recv_day < od:
        recv_day = od
    if st in ('received', 'partially_received') and recv_day > LAST_PAST:
        st = 'sent'
    exp_out = None if (st == 'draft' and random.random() < .6) else exp
    by = random.choice(purchasing + [managers[b]])
    purchase_orders.append(dict(PurchaseOrderID=next_po, OrderDate=od, ExpectedDate=exp_out, Status=st, SupplierID=s,
                                DeliveryBranchID=b, PlacedByStaffID=by))
    partial_done = False
    for k, i in enumerate(its):
        unit = item_unit[i]
        q = {'box': random.choice([5, 10, 20, 30, 50]), 'piece': random.choice([50, 100, 200, 300, 500, 1000]),
             'ml': random.choice([1000, 2000, 5000, 10000])}[unit]
        rq, ra = None, None
        if st == 'received':
            rq, ra = q, datetime.combine(recv_day, time(random.randint(9, 16), random.choice([0, 15, 30, 45])))
        elif st == 'partially_received':
            if k == len(its) - 1 and not partial_done or random.random() < .5:
                rq = money(round(q * random.uniform(.3, .8)))
                partial_done = True
            else:
                rq = q
            ra = datetime.combine(recv_day, time(random.randint(9, 16), random.choice([0, 15, 30, 45])))
        po_lines.append(dict(PurchaseOrderID=next_po, ItemID=i, OrderedQty=money(q), UnitPrice=money(sup_item[(s, i)][0]),
                             ReceivedQty=None if rq is None else money(rq), ReceivedAt=ra))
    next_po += 1

# ------------------------------------------------------------------ STOCK TRANSFERS
transfers, transfer_items = [], []
next_tr = 6
for _ in range(15):
    fb = random.choice(ALL_BRANCHES)
    same_city = [b for b in ALL_BRANCHES if b != fb and BRANCH_CITY[b] == BRANCH_CITY[fb]]
    tb = random.choice(same_city or [b for b in ALL_BRANCHES if b != fb])
    td = date(2026, 2, 1) + timedelta(days=random.randint(0, 322))
    st = weighted([('received', 75), ('cancelled', 12), ('shipped', 5), ('requested', 8)]) if td < date(2026, 12, 10) \
        else weighted([('shipped', 40), ('requested', 45), ('cancelled', 15)])
    transfers.append(dict(TransferID=next_tr, TransferDate=td, Status=st, FromBranchID=fb, ToBranchID=tb,
                          InitiatedByStaffID=random.choice([managers[fb]] + purchasing)))
    for i in random.sample(sorted(stock_items[fb]), random.choice([1, 2, 2, 3])):
        if (tb, i) == (2, 7):
            continue
        q = {'box': random.choice([2, 5, 10]), 'piece': random.choice([20, 50, 100]), 'ml': random.choice([500, 1000])}[item_unit[i]]
        transfer_items.append(dict(TransferID=next_tr, ItemID=i, Quantity=money(q)))
    if not any(t['TransferID'] == next_tr for t in transfer_items):
        i = random.choice(sorted(stock_items[fb] - {7}))
        transfer_items.append(dict(TransferID=next_tr, ItemID=i, Quantity=money(10)))
    next_tr += 1

# ------------------------------------------------------------------ APPOINTMENTS
FIX_APPTS = [  # (id, schedule, start, status)
    (1, 1, datetime(2026, 11, 30, 9, 0), 'completed'), (2, 1, datetime(2026, 12, 7, 9, 20), 'completed'),
    (3, 3, datetime(2026, 12, 1, 9, 15), 'completed'), (4, 5, datetime(2026, 12, 4, 10, 30), 'completed'),
    (5, 5, datetime(2026, 12, 11, 11, 0), 'completed'), (6, 4, datetime(2026, 12, 10, 10, 0), 'no_show'),
    (7, 2, datetime(2026, 12, 2, 13, 20), 'cancelled'), (8, 2, datetime(2026, 12, 9, 13, 40), 'cancelled'),
    (9, 2, datetime(2027, 1, 6, 14, 0), 'scheduled'), (10, 3, datetime(2026, 12, 15, 10, 0), 'cancelled')]
taken = {(s, st) for _, s, st, status in FIX_APPTS if status != 'cancelled'}   # (schedule, start)
doctor_busy = {}
for _, s, st, status in FIX_APPTS:
    if status != 'cancelled':
        doctor_busy.setdefault(sched_info[s][0], set()).add(st)

def slots_of(sid, day):
    doc, w, st, en, sl, vf, vt, b = sched_info[sid]
    if wd(day) != w or day < vf or (vt and day > vt) or day in leave_days.get(doc, set()):
        return []
    if not staff_info[doc]['active'] or day == TODAY:
        return []
    out_, t = [], datetime.combine(day, st)
    end = datetime.combine(day, en)
    while t + timedelta(minutes=sl) <= end:
        out_.append(t)
        t += timedelta(minutes=sl)
    return out_

def patient_ok(pid, spec, day, booked):
    if pinfo[pid]['reg'] >= booked:
        return False
    a = age_on(pid, day)
    if spec == 'Pediatrics':
        return a < 18
    if spec == 'Gynecology':
        return pinfo[pid]['sex'] == 'F' and a >= 16
    if spec in ('Cardiology', 'Internal Medicine', 'Neurology'):
        return a >= 18
    return a >= 18 or random.random() < .15

PIDS = [p['PatientID'] for p in patients]
by_home = {}
for pid in PIDS:
    by_home.setdefault(pinfo[pid]['home'], []).append(pid)

def pick_patient(spec, branch, day, booked):
    pool = by_home.get(branch, []) if random.random() < .85 else PIDS
    for _ in range(60):
        pid = random.choice(pool or PIDS)
        if patient_ok(pid, spec, day, booked):
            return pid
    for pid in random.sample(PIDS, len(PIDS)):
        if patient_ok(pid, spec, day, booked):
            return pid
    return None

appointments = []
next_appt = 11

def make_booking(start, branch):
    lead = int(weighted([(0, 2), (1, 4), (2, 4), (3, 4), (5, 4), (7, 4), (10, 3), (14, 3), (21, 2), (30, 1)]))
    bdate = start.date() - timedelta(days=lead)
    booked = datetime.combine(bdate, time(random.randint(8, 20), random.randint(0, 59)))
    if booked >= start - timedelta(minutes=30):
        booked = start - timedelta(hours=random.randint(2, 20))
    if booked.date() > LAST_PAST:
        booked = datetime.combine(LAST_PAST, time(random.randint(9, 17), random.randint(0, 59)))
    channel = weighted([('online', 45), ('phone', 30), ('reception', 25)])
    reg_by = None if channel == 'online' else random.choice(receptionists[branch])
    if reg_by is not None and not staff_info[reg_by]['active']:
        reg_by = receptionists[branch][0]
    return booked, channel, reg_by

def new_appt(sid, start, pid, booked, channel, reg_by, resched_from=None):
    global next_appt
    a = dict(AppointmentID=next_appt, AppointmentStart=start, Status='scheduled', BookedAt=booked, Channel=channel,
             CheckedInAt=None, CancelledAt=None, CancelReason=None, PatientID=pid, ScheduleID=sid,
             RegisteredByStaffID=reg_by, RescheduledFromID=resched_from)
    next_appt += 1
    appointments.append(a)
    return a

def free_slot_after(doc, after, days=21):
    """next free slot of the doctor between after+1 day and after+days"""
    sids = [s for s, v in sched_info.items() if v[0] == doc]
    for k in range(1, days + 1):
        day = after.date() + timedelta(days=k)
        if day == TODAY or day > FUTURE_TO:
            continue
        cand = [(s, t) for s in sids for t in slots_of(s, day)
                if (s, t) not in taken and t not in doctor_busy.get(doc, set())]
        if cand:
            return random.choice(cand)
    return None

all_days = list(daterange(HIST_FROM, FUTURE_TO))
for sid in sorted(sched_info):
    doc, w, st, en, sl, vf, vt, b = sched_info[sid]
    spec = staff_info[doc]['specialty']
    for day in all_days:
        for t in slots_of(sid, day):
            past = day < TODAY
            p_book = BOOK_PAST if past else BOOK_FUTURE
            if (sid, t) in taken or t in doctor_busy.get(doc, set()) or random.random() > p_book:
                continue
            booked, channel, reg_by = make_booking(t, b)
            pid = pick_patient(spec, b, day, booked)
            if pid is None:
                continue
            a = new_appt(sid, t, pid, booked, channel, reg_by)
            taken.add((sid, t))
            doctor_busy.setdefault(doc, set()).add(t)

# outcome of every appointment (rescheduling creates new appointments, handled in the same loop)
i = 0
while i < len(appointments):
    a = appointments[i]
    i += 1
    start = a['AppointmentStart']
    doc, w, st, en, sl, vf, vt, b = sched_info[a['ScheduleID']]
    if start.date() < TODAY:
        outcome = weighted([('completed', 78), ('no_show', 7), ('cancel', 15)])
    else:
        outcome = weighted([('scheduled', 90), ('cancel', 10)])
    if outcome == 'cancel':
        latest = min(start - timedelta(hours=1), datetime.combine(LAST_PAST, time(18, 0)))
        if latest <= a['BookedAt'] + timedelta(minutes=10):
            outcome = 'completed' if start.date() < TODAY else 'scheduled'
    if outcome == 'cancel':
        span = (latest - a['BookedAt']).total_seconds()
        ca = a['BookedAt'] + timedelta(seconds=random.uniform(.2, 1) * span)
        ca = ca.replace(second=0, microsecond=0)
        reason = weighted([('patient_request', 60), ('clinic_request', 15), ('rescheduled', 25)])
        nxt = None
        if reason == 'rescheduled':
            nxt = free_slot_after(doc, max(ca, start - timedelta(days=3)))
            if nxt is None or nxt[1] <= ca + timedelta(hours=2):
                reason = 'patient_request'
                nxt = None
        a.update(Status='cancelled', CancelledAt=ca, CancelReason=reason)
        taken.discard((a['ScheduleID'], start))
        doctor_busy.get(doc, set()).discard(start)
        if nxt:
            s2, t2 = nxt
            b2 = sched_info[s2][7]
            reg = a['RegisteredByStaffID'] if a['Channel'] != 'online' else None
            na = new_appt(s2, t2, a['PatientID'], ca, a['Channel'], reg, resched_from=a['AppointmentID'])
            taken.add((s2, t2))
            doctor_busy.setdefault(doc, set()).add(t2)
    elif outcome == 'completed':
        a.update(Status='completed', CheckedInAt=start - timedelta(minutes=random.choice([5, 8, 10, 12, 15, 20, 25])))
    elif outcome == 'no_show':
        a.update(Status='no_show')

# ------------------------------------------------------------------ EXAMINATIONS and everything after
exams, diagnoses, prescriptions, lab_requests, procedures = [], [], [], [], []
invoices, invoice_lines, payments = [], [], []
next_exam, next_proc, next_inv = 6, 7, 6
device_busy = {}

def lab_value(sid):
    sample, unit, lo, hi, mean, sd, dec = LAB[sid]
    v = random.gauss(mean, sd)
    floor = {7: 0.05, 29: 0.1, 8: 4.6}.get(sid, max(0.1, lo * 0.4))
    v = max(floor, v)
    if sid == 8:
        v = min(v, 8.8)
    return D(str(round(v, dec)))

def book_device(bid, dtype, start, minutes):
    did = device_for(bid, dtype, start.date())
    if did is None:
        return None, None
    t = start
    for _ in range(8):
        busy = device_busy.setdefault(did, [])
        end = t + timedelta(minutes=minutes)
        if all(end <= s or t >= e for s, e in busy):
            busy.append((t, end))
            return did, t
        t += timedelta(minutes=minutes)
    return None, None

for a in sorted([x for x in appointments if x['Status'] == 'completed'], key=lambda x: x['AppointmentStart']):
    doc, w, st, en, sl, vf, vt, b = sched_info[a['ScheduleID']]
    spec = staff_info[doc]['specialty']
    sp = SPEC[spec]
    started = a['AppointmentStart'] + timedelta(minutes=random.choice([0, 2, 4, 5, 8, 10, 12]))
    complaint, finding = random.choice(sp['cases'])
    notes = random.choice([None, None, 'Control in one month', 'Control in two weeks', 'Lifestyle advice given',
                           'Results will be discussed by phone', 'Referred for further tests'])
    eid = next_exam
    next_exam += 1
    exams.append(dict(ExaminationID=eid, StartedAt=started, Complaint=N(complaint), Findings=N(finding),
                      DoctorNotes=N(notes) if notes else None, AppointmentID=a['AppointmentID']))
    # diagnoses: one primary, up to two secondary
    codes = random.sample(sp['dx'], random.choice([1, 1, 2, 2, 3]))
    for k, c in enumerate(codes):
        diagnoses.append(dict(DiagnosisCode=c, ExaminationID=eid, IsPrimary=(k == 0)))
    meds = set()
    for c in codes:
        if c in RX and random.random() < (.8 if c == codes[0] else .4):
            m = random.choice(RX[c])
            if m[0] not in meds:
                meds.add(m[0])
                prescriptions.append(dict(Medication=N(m[0]), ExaminationID=eid, Dose=N(m[1]), Frequency=N(m[2]), DurationDays=m[3]))
    # lab tests
    labs = []
    for sid, pr in sp['labs']:
        if random.random() < pr:
            labs.append(sid)
    for sid in labs:
        res_at = started + timedelta(hours=random.randint(3, 8), minutes=random.choice([0, 10, 20, 30, 40, 50]))
        if res_at.date() >= TODAY or (started.date() >= date(2026, 12, 19) and random.random() < .5):
            lab_requests.append(dict(ExaminationID=eid, ServiceID=sid, ResultValue=None, ResultAt=None))
        else:
            lab_requests.append(dict(ExaminationID=eid, ServiceID=sid, ResultValue=lab_value(sid), ResultAt=res_at))
    # procedures
    performed = []
    last_end = started + timedelta(minutes=sl)
    for sid, pr in sp['procs']:
        if random.random() >= pr:
            continue
        dur, rtype, dtype = PROC[sid]
        rooms_ = room_of(b, rtype)
        if not rooms_:
            continue
        later = random.random() < .2   # planned for another day
        if later:
            pday = started.date() + timedelta(days=random.randint(5, 25))
            if pday == TODAY:
                pday += timedelta(days=1)
            ps = datetime.combine(pday, time(random.choice([9, 10, 11, 14, 15, 16]), random.choice([0, 30])))
        else:
            ps = last_end + timedelta(minutes=random.choice([5, 10, 15, 20]))
            ps = ps.replace(minute=(ps.minute // 5) * 5)
        did, ps = book_device(b, dtype, ps, dur)
        if did is None:
            continue
        pe = ps + timedelta(minutes=dur)
        if ps.date() < TODAY:
            status = 'cancelled' if random.random() < .07 else 'performed'
        else:
            status = 'cancelled' if random.random() < .08 else 'scheduled'
        performed_at = ps + timedelta(minutes=random.choice([0, 2, 3, 5])) if status == 'performed' else None
        note = None
        if status == 'performed':
            note = random.choice(['No abnormality', 'Findings explained to the patient', 'Normal result',
                                  'Small finding, control advised', 'Completed without complication'])
        procedures.append(dict(ProcedureID=next_proc, ScheduledStart=ps, ScheduledEnd=pe, Status=status,
                               PerformedAt=performed_at, Notes=N(note) if note else None, ServiceID=sid, ExaminationID=eid,
                               BranchID=b, RoomNo=random.choice(rooms_), DeviceID=did, PerformedByStaffID=doc))
        next_proc += 1
        if status == 'performed':
            performed.append((sid, performed_at + timedelta(minutes=dur)))
        if not later:
            last_end = pe
    # invoice (not yet issued for the last two working days)
    if started.date() >= date(2026, 12, 19):
        continue
    same_day_done = [t for _, t in performed if t.date() == started.date()]
    issued = max([started + timedelta(minutes=random.randint(25, 60))] + [t + timedelta(minutes=10) for t in same_day_done])
    if any(t.date() != started.date() for _, t in performed):
        issued = max(t for _, t in performed) + timedelta(minutes=15)
    if issued.date() >= TODAY:
        continue
    comp = insurer_on(a['PatientID'], started.date(), SPECIALTY_CONSULT[spec])
    lines = [(SPECIALTY_CONSULT[spec], 1)] + [(s, 1) for s in labs] + [(s, 1) for s, _ in performed]
    seen, inv_lines = set(), []
    for s, q in lines:
        if s in seen:
            continue
        seen.add(s)
        price = SERVICE_PRICE[s]
        pct = cov.get(comp, {}).get(s, 0) if comp else 0
        ins = money(price * q * pct / 100)
        inv_lines.append(dict(InvoiceID=next_inv, ServiceID=s, Quantity=q, UnitPrice=price, InsurerShare=ins))
    insurer_total = sum(l['InsurerShare'] for l in inv_lines)
    patient_total = sum(l['UnitPrice'] * l['Quantity'] - l['InsurerShare'] for l in inv_lines)
    age_days = (TODAY - issued.date()).days
    claim, submitted, paid_ins = None, None, None
    if comp:
        if age_days > 45:
            claim = weighted([('paid', 70), ('partially_paid', 10), ('rejected', 5), ('submitted', 15)])
        elif age_days > 10:
            claim = weighted([('paid', 35), ('submitted', 55), ('rejected', 3), ('partially_paid', 7)])
        else:
            claim = weighted([('not_submitted', 55), ('submitted', 45)])
        if insurer_total == 0 and claim != 'not_submitted':
            claim = 'rejected'          # the insurer covers none of these services
        if claim != 'not_submitted':
            submitted = issued + timedelta(days=random.randint(0, 3), hours=random.randint(1, 6))
            if submitted.date() > LAST_PAST:
                submitted = issued + timedelta(hours=2)
        if claim == 'paid':
            paid_ins = insurer_total
        elif claim == 'partially_paid':
            paid_ins = money(insurer_total * D(str(random.uniform(.5, .9))))
        elif claim == 'rejected':
            paid_ins = D('0.00')
    invoices.append(dict(InvoiceID=next_inv, IssuedAt=issued, ClaimStatus=claim, ClaimSubmittedAt=submitted,
                         InsurerPaidAmount=paid_ins, ExaminationID=eid, CompanyID=comp,
                         PreparedByStaffID=random.choice(receptionists[b])))
    invoice_lines.extend(inv_lines)
    # payments by the patient (BR-26: never more than the patient share)
    if patient_total > 0:
        kind = weighted([('full', 85), ('partial', 10), ('none', 5)] if age_days > 30 else
                        [('full', 70), ('partial', 15), ('none', 15)] if age_days > 7 else
                        [('full', 45), ('partial', 20), ('none', 35)])
        if kind == 'full':
            parts = [patient_total] if random.random() < .8 else None
            if parts is None:
                first = money(patient_total * D(str(random.uniform(.3, .7))))
                parts = [first, patient_total - first]
        elif kind == 'partial':
            parts = [money(patient_total * D(str(random.uniform(.2, .8))))]
        else:
            parts = []
        t = issued + timedelta(minutes=random.randint(2, 15))
        for k, amt in enumerate(parts):
            if amt <= 0:
                continue
            if k > 0:
                t = t + timedelta(days=random.randint(3, 30), hours=random.randint(1, 5))
            if t.date() > LAST_PAST:
                break
            payments.append(dict(PaidAt=t.replace(second=0, microsecond=0), InvoiceID=next_inv, Amount=amt,
                                 Method=weighted([('card', 60), ('cash', 25), ('transfer', 15)])))
    next_inv += 1

# ------------------------------------------------------------------ USER ACCOUNTS (Step #4 login)
def pw_hash(salt):
    return hashlib.sha512(salt + DEMO_PASSWORD.encode('utf-16-le')).digest()
accounts = []
used_users = set()
fix_staff_names = {1: ('Ahmet', 'Yılmaz'), 2: ('Elif', 'Demir'), 3: ('Mehmet', 'Kaya'), 4: ('Ayşe', 'Çelik'),
                   5: ('Fatma', 'Koç'), 6: ('Emre', 'Aydın'), 7: ('Selin', 'Yıldız'), 8: ('Hakan', 'Öztürk'),
                   9: ('Derya', 'Arslan'), 10: ('Murat', 'Şahin')}
names = dict(fix_staff_names)
for s in staff:
    names[s['StaffID']] = (str(s['FirstName']), str(s['LastName']))
uid = 1
def username(fn, ln):
    base = f'{ascii_tr(fn)}.{ascii_tr(ln)}'
    u, k = base, 2
    while u in used_users:
        u, k = f'{base}{k}', k + 1
    used_users.add(u)
    return u
for sid in sorted(staff_info):
    info = staff_info[sid]
    salt = random.getrandbits(128).to_bytes(16, 'big')
    created = datetime.combine(max(info['hire'], date(2026, 1, 5)), time(9, 0))
    last = None if random.random() < .1 else created + timedelta(days=random.randint(1, 300), hours=random.randint(0, 8))
    if last and last.date() > LAST_PAST:
        last = datetime.combine(LAST_PAST, time(17, 30))
    accounts.append(dict(UserID=uid, Username=username(*names[sid]), PasswordHash=pw_hash(salt), PasswordSalt=salt,
                         Role=info['type'], StaffID=sid, PatientID=None, IsActive=info['active'],
                         CreatedAt=created, LastLoginAt=last))
    uid += 1
for p in random.sample(patients, 15):
    salt = random.getrandbits(128).to_bytes(16, 'big')
    created = max(p['RegisteredAt'], datetime(2026, 1, 5, 9, 0)) + timedelta(hours=1)
    if created.date() > LAST_PAST:
        continue
    last = None if random.random() < .3 else min(created + timedelta(days=random.randint(1, 200)), datetime(2026, 12, 21, 20, 0))
    if last and last < created:
        last = None
    accounts.append(dict(UserID=uid, Username=username(str(p['FirstName']), str(p['LastName'])), PasswordHash=pw_hash(salt),
                         PasswordSalt=salt, Role='patient', StaffID=None, PatientID=p['PatientID'], IsActive=True,
                         CreatedAt=created, LastLoginAt=last))
    uid += 1

# ------------------------------------------------------------------ VALIDATION
def validate():
    errs = []
    def chk(cond, msg):
        if not cond:
            errs.append(msg)
    # appointments
    apid = {a['AppointmentID']: a for a in appointments}
    seen_slot = set()
    resched_targets = set()
    for a in appointments:
        st = a['Status']
        chk(a['BookedAt'] < a['AppointmentStart'], f"appt {a['AppointmentID']} booked after start")
        chk((st == 'cancelled') == (a['CancelReason'] is not None), f"appt {a['AppointmentID']} reason")
        chk((st == 'cancelled') == (a['CancelledAt'] is not None), f"appt {a['AppointmentID']} cancelledAt")
        chk(a['AppointmentStart'].date() != TODAY, f"appt {a['AppointmentID']} on {TODAY}")
        if st == 'scheduled':
            chk(a['AppointmentStart'].date() > TODAY, f"appt {a['AppointmentID']} scheduled in the past")
        if st in ('completed', 'no_show'):
            chk(a['AppointmentStart'].date() < TODAY, f"appt {a['AppointmentID']} done in the future")
        if st == 'cancelled':
            chk(a['BookedAt'] <= a['CancelledAt'] <= a['AppointmentStart'], f"appt {a['AppointmentID']} cancel time")
            chk(a['CancelledAt'].date() <= LAST_PAST, f"appt {a['AppointmentID']} cancelled in the future")
        chk(st == 'completed' or a['CheckedInAt'] is None, f"appt {a['AppointmentID']} checkin")
        if st != 'cancelled':
            key = (a['ScheduleID'], a['AppointmentStart'])
            chk(key not in seen_slot, f"double booking {key}")
            seen_slot.add(key)
        chk(a['AppointmentStart'] in slots_of(a['ScheduleID'], a['AppointmentStart'].date()), f"appt {a['AppointmentID']} not on a slot")
        chk(pinfo[a['PatientID']]['reg'] < a['BookedAt'], f"appt {a['AppointmentID']} before registration")
        if a['RescheduledFromID']:
            chk(a['RescheduledFromID'] not in resched_targets, "resched unique")
            resched_targets.add(a['RescheduledFromID'])
            prev = apid[a['RescheduledFromID']]
            chk(prev['CancelReason'] == 'rescheduled', f"resched source {prev['AppointmentID']} not rescheduled")
        if a['RegisteredByStaffID']:
            chk(staff_info[a['RegisteredByStaffID']]['type'] == 'receptionist', 'registered by non-receptionist')
    for v in sched_info.values():
        chk(v[6] is None or v[6] >= v[5], 'schedule ValidTo')
    # examinations
    for e in exams:
        a = apid[e['AppointmentID']]
        chk(a['Status'] == 'completed' and a['CheckedInAt'] <= e['StartedAt'], f"BR-22 exam {e['ExaminationID']}")
    chk(len({e['AppointmentID'] for e in exams}) == len(exams), 'exam per appointment')
    prim = {}
    for d in diagnoses:
        prim[d['ExaminationID']] = prim.get(d['ExaminationID'], 0) + (1 if d['IsPrimary'] else 0)
    chk(all(v == 1 for v in prim.values()), 'one primary diagnosis')
    chk(len({(d['DiagnosisCode'], d['ExaminationID']) for d in diagnoses}) == len(diagnoses), 'diagnosis PK')
    chk(len({(p['Medication'], p['ExaminationID']) for p in prescriptions}) == len(prescriptions), 'prescription PK')
    chk(len({(l['ExaminationID'], l['ServiceID']) for l in lab_requests}) == len(lab_requests), 'lab PK')
    for l in lab_requests:
        chk((l['ResultValue'] is None) == (l['ResultAt'] is None), 'lab both or none')
    for p in procedures:
        chk(p['ScheduledEnd'] > p['ScheduledStart'], 'proc dates')
        chk((p['Status'] == 'performed') == (p['PerformedAt'] is not None), 'proc performedAt')
        chk(room_types[(p['BranchID'], p['RoomNo'])] == PROC[p['ServiceID']][1], 'proc room type')
        chk(device_info[p['DeviceID']]['type'] == PROC[p['ServiceID']][2], 'proc device type')
    # invoices and payments
    share = {}
    for l in invoice_lines:
        ps = l['UnitPrice'] * l['Quantity'] - l['InsurerShare']
        chk(ps >= 0 and l['InsurerShare'] >= 0, 'line shares')
        share[l['InvoiceID']] = share.get(l['InvoiceID'], D(0)) + ps
    chk(len({(l['InvoiceID'], l['ServiceID']) for l in invoice_lines}) == len(invoice_lines), 'line PK')
    paid = {}
    for p in payments:
        paid[p['InvoiceID']] = paid.get(p['InvoiceID'], D(0)) + p['Amount']
        chk(p['Amount'] > 0, 'payment > 0')
    for k, v in paid.items():
        chk(v <= share[k], f'BR-26 invoice {k}')
    chk(len({(p['PaidAt'], p['InvoiceID']) for p in payments}) == len(payments), 'payment PK')
    for inv in invoices:
        chk((inv['CompanyID'] is None) == (inv['ClaimStatus'] is None), 'claim only with insurer')
        chk(inv['ClaimSubmittedAt'] is None or inv['ClaimSubmittedAt'] >= inv['IssuedAt'], 'claim after issue')
    chk(len({i['ExaminationID'] for i in invoices}) == len(invoices), 'invoice per exam')
    # purchase orders
    for l in po_lines:
        chk(l['ReceivedQty'] is None or 0 <= l['ReceivedQty'] <= l['OrderedQty'], 'received qty')
    chk(len({(l['PurchaseOrderID'], l['ItemID']) for l in po_lines}) == len(po_lines), 'PO line PK')
    for po in purchase_orders:
        chk(po['ExpectedDate'] is None or po['ExpectedDate'] >= po['OrderDate'], 'PO expected')
    chk(len({(t['TransferID'], t['ItemID']) for t in transfer_items}) == len(transfer_items), 'transfer item PK')
    for t in transfers:
        chk(t['FromBranchID'] != t['ToBranchID'], 'transfer branches')
    # fixtures that tests rely on
    chk(all(a['PatientID'] > FIX_PATIENTS for a in appointments), 'generated appointment for a fixture patient')
    chk((2, 7) not in {(r['BranchID'], r['ItemID']) for r in branch_stock}, 'branch 2 stocks item 7')
    for c, svc in cov.items():
        if c != 1:
            chk(not set(LAB_ALL) <= set(s for s, p in svc.items() if p > 0), f'insurer {c} covers all lab tests')
    chk(set(LAB_ALL) <= set(cov[1]), 'SGK must cover all lab tests')
    # misc
    chk(len({p['Phone'] for p in patient_phones}) == len(patient_phones), 'patient phone PK')
    chk(len({p['PolicyNo'] for p in policies}) == len(policies), 'policy no')
    chk(len({(p['PatientID'], p['CompanyID']) for p in policies}) == len(policies), 'policy PK')
    chk(len({(l['StartDate'], l['StaffID']) for l in leaves}) == len(leaves), 'leave PK')
    chk(all(len(p['Email'] or '') <= 40 for p in patients), 'patient email length')
    chk(all(len(s['Email']) <= 40 for s in staff), 'staff email length')
    chk(all(len(s['Email'] or '') <= 50 for s in suppliers), 'supplier email length')
    chk(all(len(str(d['DiagnosisCode'])) <= 5 for d in diagnoses), 'dx length')
    chk(all(len(str(p['Medication'])) <= 50 for p in prescriptions), 'medication length')
    chk(all(len(str(p['Frequency'])) <= 50 and len(str(p['Dose'])) <= 20 for p in prescriptions), 'dose length')
    for u in accounts:
        chk(u['LastLoginAt'] is None or u['LastLoginAt'] >= u['CreatedAt'], 'login after create')
    if errs:
        print('\n'.join(sorted(set(errs))[:40]))
        sys.exit('VALIDATION FAILED: %d problems' % len(errs))

validate()

# ------------------------------------------------------------------ WRITE FILE
fixtures = open(FIXTURES, encoding='utf-8').read().rstrip() + '\n'
counts = {}
def emit(table, cols, rows, identity=False, comment=None):
    insert(table, cols, rows, identity, comment)
    counts[table] = counts.get(table, 0) + len(rows)

emit('Branch', ['BranchID', 'Name', 'Street', 'District', 'City', 'PostalCode', 'Phone', 'ManagerStartDate', 'ManagerStaffID'],
     [dict(b, ManagerStartDate=None, ManagerStaffID=None) for b in branches], comment='branches 4-15 (managers are set after Staff)')
emit('Staff', ['StaffID', 'IdentityNo', 'FirstName', 'LastName', 'StaffType', 'Specialty', 'Title', 'Email', 'HireDate', 'IsActive', 'BranchID'],
     staff, identity=True)
out.append('')
for b in branches:
    out.append(f"UPDATE Branch SET ManagerStaffID = {b['ManagerStaffID']}, ManagerStartDate = {lit(b['ManagerStartDate'])} WHERE BranchID = {b['BranchID']};")
emit('StaffPhone', ['Phone', 'StaffID'], staff_phones)
emit('StaffLeave', ['StartDate', 'StaffID', 'EndDate', 'Reason'], leaves)
emit('Patient', ['PatientID', 'IdentityNo', 'FirstName', 'LastName', 'BirthDate', 'Sex', 'Email', 'Street', 'District', 'City',
                 'PostalCode', 'BloodType', 'RegisteredAt'], patients, identity=True)
emit('PatientPhone', ['Phone', 'PatientID'], patient_phones)
emit('PatientAllergy', ['Allergy', 'PatientID'], allergies)
emit('PatientChronicCondition', ['DiagnosisCode', 'PatientID'], chronic)
emit('Room', ['RoomNo', 'BranchID', 'RoomType', 'Floor'], rooms)
emit('DoctorSchedule', ['ScheduleID', 'WeekDay', 'StartTime', 'EndTime', 'SlotMinutes', 'ValidFrom', 'ValidTo', 'StaffID', 'BranchID'], schedules)
emit('[Service]', ['ServiceID', 'Name', 'Category', 'CurrentPrice', 'IsActive'],
     [dict(ServiceID=s, Name=N(n), Category=c, CurrentPrice=money(p), IsActive=True) for s, n, c, p in NEW_SERVICES])
emit('LabTest', ['ServiceID', 'SampleType', 'Unit', 'RefMin', 'RefMax'],
     [dict(ServiceID=s, SampleType=LAB[s][0], Unit=N(LAB[s][1]), RefMin=D(str(LAB[s][2])), RefMax=D(str(LAB[s][3]))) for s in NEW_LAB_IDS])
emit('ProcedureType', ['ServiceID', 'DurationMinutes', 'RequiredRoomType'],
     [dict(ServiceID=s, DurationMinutes=PROC[s][0], RequiredRoomType=PROC[s][1]) for s in NEW_PROC_IDS])
emit('Device', ['DeviceID', 'SerialNo', 'DeviceType', 'Model', 'Manufacturer', 'PurchaseDate', 'WarrantyEnd', 'Status', 'BranchID', 'RoomNo'], devices)
emit('DeviceMaintenance', ['MaintenanceType', 'ScheduledDate', 'DeviceID', 'CompletedDate', 'Description'], maint)
emit('InsuranceCompany', ['CompanyID', 'Name', 'Type'], insurers)
emit('InsurancePolicy', ['PatientID', 'CompanyID', 'PolicyNo', 'ValidFrom', 'ValidTo'], policies)
emit('Coverage', ['CompanyID', 'ServiceID', 'CoveragePercent'], coverage)
emit('Appointment', ['AppointmentID', 'AppointmentStart', 'Status', 'BookedAt', 'Channel', 'CheckedInAt', 'CancelledAt', 'CancelReason',
                     'PatientID', 'ScheduleID', 'RegisteredByStaffID', 'RescheduledFromID'],
     sorted(appointments, key=lambda a: a['AppointmentID']), identity=True)
emit('Examination', ['ExaminationID', 'StartedAt', 'Complaint', 'Findings', 'DoctorNotes', 'AppointmentID'], exams, identity=True)
emit('ExaminationDiagnosis', ['DiagnosisCode', 'ExaminationID', 'IsPrimary'], diagnoses)
emit('ExaminationPrescription', ['Medication', 'ExaminationID', 'Dose', 'Frequency', 'DurationDays'], prescriptions)
emit('[Procedure]', ['ProcedureID', 'ScheduledStart', 'ScheduledEnd', 'Status', 'PerformedAt', 'Notes', 'ServiceID', 'ExaminationID',
                     'BranchID', 'RoomNo', 'DeviceID', 'PerformedByStaffID'], procedures, identity=True)
emit('LabRequest', ['ExaminationID', 'ServiceID', 'ResultValue', 'ResultAt'], lab_requests)
emit('Invoice', ['InvoiceID', 'IssuedAt', 'ClaimStatus', 'ClaimSubmittedAt', 'InsurerPaidAmount', 'ExaminationID', 'CompanyID',
                 'PreparedByStaffID'], invoices, identity=True)
emit('InvoiceLine', ['InvoiceID', 'ServiceID', 'Quantity', 'UnitPrice', 'InsurerShare'], invoice_lines)
emit('InvoicePayment', ['PaidAt', 'InvoiceID', 'Amount', 'Method'], payments)
emit('Item', ['ItemID', 'Name', 'Category', 'Unit', 'UnitCost'], items)
emit('ServiceItem', ['ServiceID', 'ItemID', 'QuantityPerUse'], service_items)
emit('BranchStock', ['BranchID', 'ItemID', 'QuantityOnHand', 'CriticalLevel'], branch_stock)
emit('Supplier', ['SupplierID', 'Name', 'TaxNo', 'Email', 'Street', 'District', 'City', 'PostalCode'], suppliers)
emit('SupplierPhone', ['Phone', 'SupplierID'], supplier_phones)
emit('SupplierItem', ['SupplierID', 'ItemID', 'UnitPrice', 'LeadTimeDays'], supplier_items)
emit('PurchaseOrder', ['PurchaseOrderID', 'OrderDate', 'ExpectedDate', 'Status', 'SupplierID', 'DeliveryBranchID', 'PlacedByStaffID'],
     purchase_orders, identity=True)
emit('PurchaseOrderLine', ['PurchaseOrderID', 'ItemID', 'OrderedQty', 'UnitPrice', 'ReceivedQty', 'ReceivedAt'], po_lines)
emit('StockTransfer', ['TransferID', 'TransferDate', 'Status', 'FromBranchID', 'ToBranchID', 'InitiatedByStaffID'], transfers, identity=True)
emit('StockTransferItem', ['TransferID', 'ItemID', 'Quantity'], transfer_items)
emit('UserAccount', ['UserID', 'Username', 'PasswordHash', 'PasswordSalt', 'Role', 'StaffID', 'PatientID', 'IsActive', 'CreatedAt',
                     'LastLoginAt'], accounts, identity=True,
     comment=f"demo accounts, password '{DEMO_PASSWORD}' for all: PasswordHash = HASHBYTES('SHA2_512', PasswordSalt + CAST(N'<password>' AS varbinary(200)))")

header = """/* 03_data.sql
   Data as INSERT ... VALUES statements only (multi-row VALUES lists are fine, max 1000 rows per INSERT). Insert parents before children. No BULK INSERT / OPENROWSET / external files.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements.

   GENERATED FILE - do not edit by hand. Edit tools/fixtures.sql or tools/gen_data.py and run:
       python3 tools/gen_data.py
   Part 1: hand-written rows that the tests in 10_tests.sql refer to (patients 1-8, invoices 1-5, ...).
   Part 2: generated rows (fixed random seed, same result on every run).
   Triggers are created after this file, so this data is not checked by them; the generator checks the same rules. */

-- ===================== Part 1: test fixtures =====================
"""
body = header + fixtures + '\n-- ===================== Part 2: generated data =====================' + '\n'.join(out) + '\nGO\n'
with open(OUT, 'w', encoding='utf-8-sig', newline='\n') as f:
    f.write(body)

fix_counts = {'Branch': 3, 'Staff': 10, 'StaffPhone': 10, 'StaffLeave': 5, 'Patient': 8, 'PatientPhone': 9, 'PatientAllergy': 5,
              'PatientChronicCondition': 5, 'Room': 10, 'DoctorSchedule': 6, 'Appointment': 10, 'Examination': 5,
              'ExaminationDiagnosis': 7, 'ExaminationPrescription': 5, '[Service]': 13, 'LabTest': 5, 'ProcedureType': 5,
              'Device': 7, 'DeviceMaintenance': 5, '[Procedure]': 6, 'LabRequest': 6, 'InsuranceCompany': 5,
              'InsurancePolicy': 5, 'Coverage': 12, 'Invoice': 5, 'InvoiceLine': 15, 'InvoicePayment': 7, 'Item': 8,
              'ServiceItem': 10, 'BranchStock': 10, 'Supplier': 5, 'SupplierPhone': 5, 'SupplierItem': 9, 'PurchaseOrder': 5,
              'PurchaseOrderLine': 6, 'StockTransfer': 5, 'StockTransferItem': 6, 'UserAccount': 0}
total = 0
for t in fix_counts:
    n = fix_counts[t] + counts.get(t, 0)
    total += n
    print(f'{t:26s} {n:6d}')
print(f'{"TOTAL":26s} {total:6d}')
rows = {t: fix_counts[t] + counts.get(t, 0) for t in fix_counts}
d6 = [('total >= 1500', total >= 1500),
      ('5 transactional tables >= 200', sum(rows[t] >= 200 for t in ['Appointment', 'Examination', 'ExaminationDiagnosis',
          'LabRequest', 'Invoice', 'InvoiceLine', 'InvoicePayment', 'ExaminationPrescription', '[Procedure]']) >= 5),
      ('master tables >= 50', all(rows[t] >= 50 for t in ['Patient', 'Staff', 'Device', 'Item', 'Supplier'])),
      ('lookup tables >= 15', all(rows[t] >= 15 for t in ['Branch', '[Service]', 'InsuranceCompany', 'LabTest', 'ProcedureType', 'Room']))]
for name, ok in d6:
    print(('OK   ' if ok else 'FAIL ') + name)
if not all(ok for _, ok in d6):
    sys.exit('D6 minimums not met')
print('written', OUT)
