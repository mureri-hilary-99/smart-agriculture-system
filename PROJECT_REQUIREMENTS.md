# Project Requirements & Key Details

> Source: `Proposal 20026.docx` — "An IoT and AI-Based Crop Recommendation System Using Real-Time Soil and Weather Data"
>
> This document is a reference summary of the project proposal. It lays the groundwork for the codebase. No source code has been reviewed yet.

---

## 1. Project Overview

| Item | Detail |
|---|---|
| **Title** | An IoT and AI-Based Crop Recommendation System Using Real-Time Soil and Weather Data |
| **Team** | Group IV (7 students), Department of Information Technology, Kibabii University |
| **Degree** | Bachelor of Science in Information Technology |
| **Document type** | Concept paper / project proposal |
| **Date** | November 2026 |
| **Core idea** | Replace experience-based guesswork with farm-specific, real-time, data-driven crop recommendations for Kenyan smallholder farmers |

### Problem statement
Small-scale farmers in Kenya grow maize, beans, potatoes and vegetables under varying soil and weather conditions. Crop selection currently relies on personal experience, traditional knowledge and generalized advice, which do not reflect actual, continuously changing farm conditions. This leads to poor crop choices, reduced yields, wasted water/fertilizer/labour and financial losses. There is a need for an **integrated, low-cost, real-time, farm-specific** crop recommendation system combining live soil measurements with weather data and machine learning.

### Purpose
Develop an IoT and AI-based crop recommendation system that collects real-time soil and weather data and recommends crops suited to specific farm conditions.

### Justification
Existing tools rarely combine real-time sensor data with weather information; those that do are often expensive or aimed at large commercial farms. This system uses live readings plus AI analysis, updating recommendations as conditions change — that is its distinguishing feature.

---

## 2. Scope

### In scope
- Collect soil data using sensors.
- Collect environmental / weather data.
- Store collected data.
- Process and analyse data.
- Generate crop recommendations.
- Display recommendations to the user.
- Provide basic historical data and reports.

### Out of scope
- Pest or disease detection.
- Irrigation control.
- Fertilizer application guidance.
- Market pricing information.
- Farm equipment automation.

> The system is a **decision-support tool** limited to crop recommendation based on the measured environmental parameters. It does not directly control yield.

### Beneficiaries
- **Farmers** — data-driven, farm-specific crop recommendations.
- **Agricultural extension officers** — real-time information to complement field advice.
- **Institutions & researchers** — framework for precision agriculture / IoT / AI research.
- **Students & future developers** — reference example of integrated hardware, software, DB, IoT and AI.

### Areas of impact
- **Agricultural productivity** — better planning through improved crop selection (indirect).
- **Information Technology** — demonstration of integrating IoT, AI/ML, analytics, databases and web development.

---

## 3. Study Objectives

### System-level objectives
1. Provide real-time soil data (moisture, temperature, humidity, pH) from the farm.
2. Provide real-time weather data relevant to the farm location.
3. Recommend suitable crops based on current soil and weather conditions.
4. Present sensor readings and crop recommendations through a simple user interface.
5. Store historical soil, weather and recommendation data for monitoring and future analysis.
6. Update recommendations when environmental conditions change.

### Developer-level objectives
1. Design overall architecture (sensors → microcontroller → network → database → AI model → UI).
2. Select and integrate appropriate sensors for required soil parameters.
3. Program an ESP32 to acquire, process and transmit sensor readings.
4. Implement communication (Wi-Fi or GSM) from farm to backend.
5. Develop a database for real-time and historical soil, weather and recommendation data.
6. Identify and prepare suitable agricultural datasets for training/testing.
7. Pre-process and analyse the datasets.
8. Develop, train and evaluate an AI model for crop recommendation.
9. Design and develop a user interface dashboard for readings and recommendations.
10. Test and validate the system under real or simulated farm conditions.

---

## 4. System Requirements

### 4.1 Functional requirements
The proposed system shall:
- Allow authorized users to register and log in.
- Collect soil data from connected IoT sensors.
- Transmit sensor readings from the field to the processing/application server.
- Acquire relevant weather information from an appropriate weather-data source.
- Store soil, weather, user and crop-recommendation data in a database.
- Pre-process and validate collected soil and weather data before analysis.
- Use the trained AI model to analyse soil and weather conditions.
- Generate crop recommendations based on analysed environmental conditions.
- Provide authorized administrators with functionality to manage users, crop information, system parameters and relevant datasets.
- Allow authorized users to view previously collected environmental data and recommendation records.

### 4.2 Non-functional requirements
The proposed system shall:
- Process incoming sensor/weather data and generate recommendations without unnecessary delay.
- Operate consistently and minimize data loss during collection and transmission.
- Have a simple, easy-to-understand UI, especially for users with limited technical knowledge.
- Protect accounts and stored data via authentication, authorization and secure handling.
- Be available whenever network, hardware and external data services are operational.
- Allow future addition of crops, sensors, users and geographical locations.
- Be modular so the AI model, database, sensors or application components can be updated without a full rebuild.
- Achieve acceptable predictive performance against selected evaluation criteria.
- Communicate with supported IoT devices and external weather services through interfaces/APIs.
- Be accessible from commonly available devices (smartphones, tablets, computers), depending on final implementation.

### 4.3 Software development tools
| Tool | Purpose |
|---|---|
| Python | AI/ML, data processing, backend |
| VS Code | Code development |
| Arduino IDE | ESP32 programming |
| scikit-learn | Machine learning |
| pandas | Data processing |
| NumPy | Numerical computation |
| MySQL | Data storage |
| Weather API | Weather data |

### 4.4 Hardware requirements
| Component | Purpose |
|---|---|
| Laptop | Development, testing, running the application |
| ESP32 | Collects and transmits sensor data |
| Soil moisture sensor | Measures soil moisture |
| DHT22 | Measures temperature and humidity |
| Soil pH sensor | Measures soil acidity/alkalinity |
| Breadboard & jumper wires | Prototyping connections |
| Power supply | Powers IoT components |

### 4.5 Programming languages
- **Python** — AI/ML model, data processing, backend
- **C/C++** — ESP32 programming and sensor reading
- **HTML** — web interface structure
- **CSS** — web interface design
- **JavaScript** — interface interaction and communication

---

## 5. Literature Review — Existing Systems & Gap

| System | Summary | Successes | Failures / limitations |
|---|---|---|---|
| **Islam et al. (2023)** — ML-enabled IoT soil nutrient monitoring & crop recommendation | FC-28, DHT11, JXBS-3001 sensors; MQTT to server; ML analysis; mobile app | Automated monitoring, data-driven advice, real-time info, fertilizer support, field-tested | Sensor inaccuracy, network/power interruptions, limited environmental data, unrepresentative training data, regional overfit, hardware maintenance |
| **Cheema & Pires (2025)** — IoT soil nutrient analysis & crop recommendation | Soil moisture/temp/NPK + weather; compares Decision Tree, AdaBoost-DT, KNN, RF, SVM; AdaBoost-DT best | Real-time monitoring, data-driven selection, historical analysis | Missing/implausible sensor values, unavailable/outdated weather, out-of-range model input, server/DB/connectivity failures |
| **Kagucia (2017)** — Data-mining crop-yield prediction in Kenya | Historical rainfall, temp, soil, planting seasons, yields; decision trees/regression | Yield prediction, resource planning, risk identification, food-security planning | Poor/outdated data, historical dependence, weather variability, regional overfit, limited real-time data, high collection cost, accessibility |
| **FAO CropSuit** | Web-based geospatial crop-suitability app (GAEZ framework); soil/climate/topography, maps | Multi-factor suitability, structured assessment, decision support, crop diversification | Focus on geospatial assessment; **no ESP32 live-sensor acquisition or integrated web backend** |

**Research gap:** None of the reviewed systems combine low-cost live ESP32 sensor acquisition + weather API + an integrated Flask/MySQL web backend validated under Kenyan farming conditions. Local validation against agronomic guidance and extension officers is required.

Candidate algorithms identified in the literature: Random Forest, Decision Tree, SVM, KNN, Artificial Neural Networks, Gradient Boosting / AdaBoost.

---

## 6. Methodology & Architecture

### 6.1 Development approach
- **Agile**, iterative and incremental; short sprints of about **two weeks**.
- Each sprint delivers a small working part, tested and reviewed with the supervisor.
- Hardware, ML model, backend and dashboard are built **in parallel** and joined through a **fixed JSON data format**, allowing each part to be tested independently.
- Justification: surfaces integration risks early; suits a 7-person team splitting by component; allows supervisor/user feedback each sprint.

### 6.2 Development phases
1. **Requirements & planning** — review literature, confirm requirements, agree crop list with extension officer, work plan (Appendix A).
2. **System design** — architecture, MySQL database (users, farms, devices, sensor readings, weather readings, crops, recommendations), REST API, dashboard wireframes.
3. **Data & model development** — prepare dataset, train/compare candidate models, save best model.
4. **Hardware & firmware** — breadboard sensor node, calibrate sensors, program ESP32 in C/C++ (Arduino IDE) to read, check and send data.
5. **Backend & dashboard** — Flask service receiving readings, retrieving weather, running model, storing results; HTML/CSS/JS dashboard.
6. **Integration, testing & documentation** — connect parts, test full system, fix defects, final report.

### 6.3 System architecture (4 parts)
1. **Field / sensor node**
   - Soil moisture sensor, soil pH sensor, DHT22 connected to ESP32.
   - Takes several readings at a set interval (**every 10 minutes by default**), averages them, rejects out-of-range values.
   - Sends result as **JSON over Wi-Fi using HTTPS** to the application server.
   - Analog sensors wired to **ADC1 pins** (ADC2 unavailable while Wi-Fi is active).
   - Buffers recent unsent readings during network outages; sends them when the connection returns.
2. **Server**
   - **Flask** application in Python validates each message, stores it in **MySQL**.
   - Retrieves current weather and recent rainfall for farm coordinates from the **Open-Meteo API**.
   - Builds model input, runs the trained model, stores the recommendation.
3. **Dashboard**
   - Users sign in; see latest readings, trends and recommended crops.
   - **Three roles:** farmer, extension officer, administrator.
4. **Failure behaviour**
   - Wi-Fi down → ESP32 stores and forwards readings later.
   - Weather service unavailable → dashboard shows last known weather **marked as out of date**.

### 6.4 Dataset & model development
- **Dataset:** public Kaggle **Crop Recommendation Dataset** (Ingle) — **2,200 records, 22 crops**, features: nitrogen, phosphorus, potassium, temperature, humidity, pH, rainfall.
- **Localization:** compiled from Indian data; reduce crop list to Kenya-grown crops; verify against published agronomic guidance (KALRO, FAO EcoCrop) and an extension officer. Add crops such as potatoes, tomatoes or kale only if reliable requirement ranges exist; report their results separately.
- **Two models:**

| Input | Source | Standard model | Extended model |
|---|---|---|---|
| Soil pH | Soil pH sensor | Yes | Yes |
| Air temperature | DHT22 | Yes | Yes |
| Relative humidity | DHT22 | Yes | Yes |
| Rainfall | Open-Meteo API | Yes | Yes |
| N, P, K | User-entered from soil-test report | No | Yes |
| Soil moisture | Soil moisture sensor | No (dashboard only) | No (dashboard only) |

- **Rationale:** NPK is not measured by hardware; soil moisture is not in the public dataset, so it is stored/displayed but not used for training.
- **Preparation:** check missing/impossible values and duplicates; scale features where the algorithm needs it; sum weather-service rainfall over a period matched to the dataset (fixed during preparation).
- **Training/selection:** Decision Tree, KNN, SVM, Random Forest, Gradient Boosting with scikit-learn; **stratified 80/20 split** and **5-fold cross-validation**; compare on accuracy, macro precision, recall, F1 and confusion matrices; save the best model for each input set with **joblib** for the Flask service.
- **Targets:** at least **90% accuracy** on the held-out test set; also compare recommendations with agronomic guidance and extension-officer judgement (public-dataset accuracy alone does not prove Kenyan applicability).
- **Output:** **three most suitable crops with predicted probabilities**, so farmers see alternatives rather than a single answer.

### 6.5 Testing & validation
- **Sensor calibration:** pH with buffers 4.01 and 6.86; moisture with dry/wet references; DHT22 against a reference thermometer; record each sensor's error.
- **Unit & API testing:** validation functions, DB queries and API endpoints with `pytest`, including invalid, missing and out-of-range inputs.
- **Model evaluation:** cross-validation and held-out test-set results as described above.
- **Integration & resilience:** full sensor-to-dashboard path produces an updated recommendation **within one minute**; simulate Wi-Fi outage, unavailable weather service and faulty sensor; ensure no crash and no stale recommendation presented as current.
- **Pilot & user testing:** run on a pilot plot (or simulated setting) for **at least two weeks**; farmers and extension officers complete a short usability questionnaire; compare recommendations with local knowledge.

### 6.6 Ethics & data protection
- Voluntary participation with informed consent.
- Store only account details, farm location, sensor and recommendation data.
- Passwords stored as **hashes**; server communication uses **HTTPS**.
- Farm data accessible only to its owner, assigned extension officers and administrators.
- Handle personal data per Kenya's **Data Protection Act, 2019**; follow department procedures for human-participant work.

---

## 7. Limitations & Assumptions

### Limitations
- **Dataset availability** — model performance depends on quality, size, relevance and diversity of training data.
- **Weather-data availability** — reliable real-time/historical weather may be limited by data sources.
- **Internet/network connectivity** — remote areas may have poor connectivity, affecting IoT transmission.
- **Hardware & financial constraints** — sensor count/scope limited by cost and availability.
- **Changing environmental conditions** — current-data recommendations may become unsuitable over time.

### Assumptions
- Selected soil sensors give sufficiently reliable measurements.
- Relevant soil, weather and crop datasets are available.
- The relationship between selected conditions and crop suitability is learnable from data.
- Users have a smartphone, tablet or computer.
- Selected parameters are useful but not exhaustive.
- Supported crops have documented environmental/soil requirements.
- Stable network connection is available during development and testing.

---

## 8. Work Plan & Budget

### Work plan (12 weeks)
Requirements & planning → System design → Dataset preparation & model training → Hardware assembly, firmware & calibration → Backend & database development → Dashboard development → Integration & system testing → Pilot run & user feedback → Documentation & final report → Presentation & submission. Tasks overlap across WK2–WK12.

### Budget (KES)
| Item | Qty | Unit cost | Total |
|---|---:|---:|---:|
| ESP32 development board | 2 | 1,500 | 3,000 |
| Capacitive soil moisture sensor | 2 | 500 | 1,000 |
| Soil pH sensor with probe and signal board | 1 | 6,500 | 6,500 |
| DHT22 temperature and humidity sensor | 2 | 800 | 1,600 |
| pH buffer solution set | 1 | 800 | 800 |
| Breadboard, jumper wires and resistors | 1 | 700 | 700 |
| 5 V power supply or power bank | 1 | 1,500 | 1,500 |
| Weatherproof enclosure and cable glands | 1 | 1,500 | 1,500 |
| Web hosting for backend (6 months) | 1 | 3,000 | 3,000 |
| Internet data bundles | 1 | 3,000 | 3,000 |
| Printing, binding and stationery | 1 | 3,500 | 3,500 |
| Transport for pilot testing | 1 | 5,000 | 5,000 |
| **Subtotal** | | | **31,100** |
| **Contingency (10%)** | | | **3,110** |
| **Total** | | | **34,210** |

> Team laptops assumed available; not costed. Prices are estimates pending supplier confirmation.

---

## 9. Implications for the Codebase

Expect four separable components communicating through a **JSON contract**:
1. **ESP32 firmware** (C/C++, Arduino IDE) — reading, validation, averaging, buffering, HTTPS transmission.
2. **ML pipeline** (Python, scikit-learn, pandas, joblib) — dataset prep, two model variants, evaluation, saved artifacts.
3. **Backend** (Python/Flask + MySQL) — REST API, auth & roles, validation, persistence, weather integration, inference, history/reports.
4. **Frontend** (HTML/CSS/JS) — role-aware dashboard with latest readings, trends, recommendations and admin management.

Design priorities derived from the proposal: modularity, API-driven integration, graceful degradation (offline buffering, stale-weather labelling), security (hashed passwords, HTTPS, role-based access) and testability (`pytest` at unit/API/integration levels).
