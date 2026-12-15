# Writes a small Apple Health export.zip for the import test.
import sys, zipfile, datetime as dt
out = sys.argv[1]
recs = ['<?xml version="1.0" encoding="UTF-8"?>', '<HealthData locale="en_US">',
        ' <Me HKCharacteristicTypeIdentifierDateOfBirth="1996-03-02" HKCharacteristicTypeIdentifierBiologicalSex="HKBiologicalSexMale" HKCharacteristicTypeIdentifierBloodType="HKBloodTypeNotSet"/>']
def ts(d): return d.strftime('%Y-%m-%d %H:%M:%S') + ' -0700'
base = dt.datetime(2026, 11, 1)
for i in range(20):
    day = base + dt.timedelta(days=i)
    night = day - dt.timedelta(hours=1)
    stages = [('Core', 0, 120), ('Deep', 120, 180), ('REM', 180, 240), ('Awake', 240, 245), ('Core', 245, 480)]
    for st, a, b in stages:
        recs.append(f' <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="Apple Watch" startDate="{ts(night+dt.timedelta(minutes=a))}" endDate="{ts(night+dt.timedelta(minutes=b))}" value="HKCategoryValueSleepAnalysisAsleep{st}"/>' if st != 'Awake' else
                    f' <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="Apple Watch" startDate="{ts(night+dt.timedelta(minutes=a))}" endDate="{ts(night+dt.timedelta(minutes=b))}" value="HKCategoryValueSleepAnalysisAwake"/>')
    recs.append(f' <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="iPhone" startDate="{ts(night)}" endDate="{ts(night+dt.timedelta(hours=8))}" value="HKCategoryValueSleepAnalysisInBed"/>')
    recs.append(f' <Record type="HKQuantityTypeIdentifierHeartRateVariabilitySDNN" sourceName="Apple Watch" unit="ms" startDate="{ts(day+dt.timedelta(hours=3))}" endDate="{ts(day+dt.timedelta(hours=3, minutes=1))}" value="{48 + i % 6}">\n  <HeartRateVariabilityMetadataList></HeartRateVariabilityMetadataList>\n </Record>')
    recs.append(f' <Record type="HKQuantityTypeIdentifierRestingHeartRate" sourceName="Apple Watch" unit="count/min" startDate="{ts(day+dt.timedelta(hours=8))}" endDate="{ts(day+dt.timedelta(hours=8))}" value="{56 - i % 3}"/>')
    recs.append(f' <Record type="HKQuantityTypeIdentifierRespiratoryRate" sourceName="Apple Watch" unit="count/min" startDate="{ts(day+dt.timedelta(hours=2))}" endDate="{ts(day+dt.timedelta(hours=2))}" value="14.5"/>')
    for src, n in (('iPhone', 8000), ('Apple Watch', 9000)):
        recs.append(f' <Record type="HKQuantityTypeIdentifierStepCount" sourceName="{src}" unit="count" startDate="{ts(day+dt.timedelta(hours=12))}" endDate="{ts(day+dt.timedelta(hours=13))}" value="{n}"/>')
    for m in range(0, 16*60, 5):
        recs.append(f' <Record type="HKQuantityTypeIdentifierHeartRate" sourceName="Apple Watch" unit="count/min" startDate="{ts(day+dt.timedelta(hours=7, minutes=m))}" endDate="{ts(day+dt.timedelta(hours=7, minutes=m))}" value="68"/>')
    w0 = day + dt.timedelta(hours=18)
    for s in range(0, 45*60, 5):
        recs.append(f' <Record type="HKQuantityTypeIdentifierHeartRate" sourceName="Apple Watch" unit="count/min" startDate="{ts(w0+dt.timedelta(seconds=s))}" endDate="{ts(w0+dt.timedelta(seconds=s))}" value="158"/>')
    recs.append(f' <Workout workoutActivityType="HKWorkoutActivityTypeRunning" duration="45" durationUnit="min" sourceName="Apple Watch" startDate="{ts(w0)}" endDate="{ts(w0+dt.timedelta(minutes=45))}">')
    recs.append('  <WorkoutStatistics type="HKQuantityTypeIdentifierActiveEnergyBurned" sum="480" unit="Cal"/>')
    recs.append('  <WorkoutStatistics type="HKQuantityTypeIdentifierDistanceWalkingRunning" sum="5.2" unit="mi"/>')
    recs.append(' </Workout>')
recs.append('</HealthData>')
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    z.writestr('apple_health_export/export.xml', '\n'.join(recs))
    z.writestr('apple_health_export/export_cda.xml', '<x/>')
