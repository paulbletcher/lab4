"""Build a reviewed, selective DE04 submission. Never copies clinical inputs/secrets.

Run from the project root: python -B scripts/package_submission.py
This copies final artifacts only; it never moves/deletes originals or runs SQL.
"""
from pathlib import Path
import csv
import hashlib
import json
import os
import re
import shutil

ROOT=Path(__file__).resolve().parents[1]
DEST=ROOT/'submission'
GROUPS=['01_written_diagnosis','02_reporting_layer','03_decision_notes','04_client_memo','05_additional_improvement']
mapping={}


def add(relative,group):
    p=ROOT/relative
    if not p.is_file():raise FileNotFoundError(relative)
    mapping[p.resolve()]=DEST/GROUPS[group-1]/relative


def add_tree(relative,group,patterns=('*',)):
    for p in sorted((ROOT/relative).rglob('*')):
        if p.is_file() and '__pycache__' not in p.parts and any(p.match(pattern) for pattern in patterns):
            add(p.relative_to(ROOT).as_posix(),group)


def main():
    for name in ['final_written_diagnosis.md']:
        add('docs/memos/'+name,1)
    add_tree('docs/diagnosis',1,('*.md',))
    for name in ['source_erd.md','source_schema_analysis.md','normalization_assessment.md','relationship_validation.md','logical_relationships.md','provider_history_recoverability.md']:
        add('docs/architecture/'+name,1)
    for folder in ['sql/01_source_analysis','sql/02_baseline_queries','sql/03_data_quality']:
        add_tree(folder,1,('*.sql',))
    for name in ['investigation.json','validation.json']:
        add('results/data_quality/'+name,1)
    for p in (ROOT/'results/validation/phase6_initial_comparison').glob('source_*.csv'):
        add(p.relative_to(ROOT).as_posix(),1)
    add('docs/memos/reporting_layer_handover.md',2)
    for name in ['architecture_overview.md','reporting_erd.md','reporting_model.md','grain_definition.md','dimension_design.md','bridge_design.md','provider_history_design.md','refresh_design.md','business_requirements.md']:
        add('docs/architecture/'+name,2)
    for folder in ['sql/04_reporting_ddl','sql/05_data_loading','sql/07_reporting_queries','sql/08_validation']:
        add_tree(folder,2,('*.sql',))
    add('scripts/refresh_reporting.py',2)
    add('results/validation/phase6_final_summary.md',2)
    for p in (ROOT/'results/validation').rglob('*summary.md'):
        add(p.relative_to(ROOT).as_posix(),2)
    for p in (ROOT/'results/validation/phase6_initial_comparison').glob('reporting_*.csv'):
        add(p.relative_to(ROOT).as_posix(),2)
    add_tree('results/performance',2,('*.md',))
    # Keep four authoritative manifests and all 16 plans, not generated SQL,
    # raw datasets, development console logs or redundant stage artifacts.
    for layer,group in [('baseline',1),('reporting',2)]:
        for scale in ['default_scale','3x_scale']:
            base=ROOT/'results'/layer/scale/'measurements'
            for run in sorted(base.glob('run_*')):
                if (run/'measurements.json').exists():
                    add((run/'measurements.json').relative_to(ROOT).as_posix(),group)
                    for p in run.glob('*/explain_analyze_buffers.json'):
                        add(p.relative_to(ROOT).as_posix(),group)
    add_tree('docs/adrs',3,('*.md',))
    add('docs/design_notes/nosql_evaluation.md',3)
    add('docs/memos/storage_recommendation.md',3)
    for suffix in ['md','pdf']:add('docs/memos/client_memo.'+suffix,4)
    add('docs/design_notes/refresh_monitoring.md',5)
    add('docs/project/final_quality_review.md',5)
    add_tree('sql/10_monitoring',5,('*.sql',))
    for name in ['test_refresh_monitoring.py','test_benchmark_configuration.py','run_monitoring_lab_checks.py']:
        add('tests/'+name,5)
    for p in (ROOT/'results/monitoring').iterdir():
        if p.is_file() and p.suffix in {'.json','.txt'} and not p.name.startswith('protected_files_'):
            add(p.relative_to(ROOT).as_posix(),5)
    (DEST).mkdir(exist_ok=True)
    forbidden={'patient_id','patient_key','source_patient_id','first_name','last_name','full_name','dob','date_of_birth','npi','address'}
    for src,dst in mapping.items():
        assert DEST.resolve() in dst.resolve().parents
        assert '.env' not in src.name and 'data/source' not in src.as_posix()
        if src.suffix=='.csv':
            with src.open(encoding='utf-8-sig',newline='') as f:
                header=next(csv.reader(f))
            assert not forbidden.intersection(header), 'Unreviewed identifiable CSV columns'
        dst.parent.mkdir(parents=True,exist_ok=True)
        if src.suffix=='.md':
            text=src.read_text(encoding='utf-8-sig')
            def link(match):
                label,raw=match.groups();target=raw.strip('<>')
                if target.startswith(('https://','http://')):return match.group(0)
                location,_,anchor=target.partition('#')
                candidate=(Path(location) if re.match(r'^[A-Za-z]:',location) else src.parent/location).resolve()
                if candidate in mapping:
                    rel=os.path.relpath(mapping[candidate],dst.parent).replace('\\','/')
                    return f'[{label}]({rel}'+('#'+anchor if anchor else '')+')'
                if candidate.is_dir():
                    files=[(a,b) for a,b in mapping.items() if candidate in a.parents]
                    if files:
                        rel=os.path.relpath(files[0][1].parent,dst.parent).replace('\\','/')
                        return f'[{label}]({rel}/)'
                return label+' (reference retained in working project or supplied separately)'
            text=re.sub(r'\[([^\]]+)\]\(([^)]+)\)',link,text)
            dst.write_text(text,encoding='utf-8')
        else:shutil.copyfile(src,dst)
    intros=[
        'Start with docs/memos/final_written_diagnosis.md, then the detailed findings and saved source aggregate answers. Timings are 4x/default and 12x/triple-default; CSV report outputs are original-sized.',
        'Start with docs/memos/reporting_layer_handover.md. DDL, refresh, transformations, report SELECTs, saved validation, authoritative timing manifests and plans are included. Never execute source reset/load scripts. New installations apply DDL 09 before validator 08.',
        'Six accepted ADRs, the four-family NoSQL/CAP evaluation and the storage recommendation. Original decisions were not modified. Link-only changes in submission copies make included references portable.',
        'client_memo.pdf is the rendered, verified one-page memo. The Markdown source is provided for editing. Figures come from saved Phase 6/7 evidence and the controlled original-sized monitoring refresh.',
        'Start with docs/design_notes/refresh_monitoring.md and docs/project/final_quality_review.md. Actual integration evidence is under results/monitoring. The integration harness is opt-in and intended for the verified working lab; do not run it against an unknown environment.'
    ]
    for group,intro in zip(GROUPS,intros):
        (DEST/group/'README.md').write_text('# '+group.replace('_',' ')+'\n\n'+intro+'\n',encoding='utf-8')
    readme='''# HealthTech Analytics - Final DE04 submission

Prepared 2026-12-04. This package contains five reviewed deliverable groups, not the entire working project. No credentials, raw clinical CSVs or database dumps are included. The existing local project remains the executable working baseline.

## Reading order

1. [Written diagnosis](01_written_diagnosis/README.md): original report answers, risk-ranked findings, detection evidence, normalization and historical recoverability.
2. [Working reporting layer](02_reporting_layer/README.md): architecture/ERDs, DDL, refresh and transformations, four report queries, results, reconciliation and saved performance evidence.
3. [Decision notes](03_decision_notes/README.md): exactly six accepted ADRs; NoSQL/CAP evaluation and PostgreSQL recommendation.
4. [One-page client memo](04_client_memo/docs/memos/client_memo.pdf): recommendation, performance, findings, monitoring and next steps in business language.
5. [Additional improvement](05_additional_improvement/README.md): persistent refresh monitoring, queries, isolated tests and actual success/failure/skip/freshness evidence.

## Scale and evidence

Generator default is factor 4; three times default is factor 12. Original-sized report CSVs are labelled separately. Cold timings, all warm samples, median warm timings and all 16 original/reporting plans are saved. No Phase 7 benchmarks were repeated. The four required reports reconcile under the adopted patient, unknown-member, readmission and financial rules.

## Tests actually executed in final completion

- Additive monitoring DDL and operational catalog validation: PASS (17 tables, 98 columns, 58 constraints, 19 explicit indexes).
- 48 isolated unit/configuration tests: PASS; no failures/errors.
- Original-sized successful refresh: PASS; 698,172 verified source records, 199,120 ms.
- Controlled PostgreSQL P0001 failure before commit: PASS; history survived rollback; prior table fingerprints and publication metadata unchanged.
- Lock-held skipped refresh: PASS; no source connection, unchanged publication, zero exit code.
- All four monitoring SQL files: executed successfully. Fresh/stale/never-published fixtures: PASS, using read-only synthetic inputs, with demonstration thresholds rather than an invented SLA.
- Source before/after aggregate counts and ordered row checksums: unchanged. All source connections were read-only.
- One-page memo PDF: rendered and inspected. Core schema validator and ERD column inventory cover actual deployed objects.

## Operation and reproduction

Use the preserved working project and its private local environment settings. The reporting refresh is scripts/refresh_reporting.py in group 02; its SQL staging/transformation paths are preserved. The original 16 reporting tables plus monitoring table must exist before running it. DDL 09 is additive and deliberately rejects an existing conflicting table; validator 08 runs after installation. Monitoring query commands and owner responsibilities are in the improvement document. No scheduler, automatic notification or automatic interrupted-run reconciliation is installed. Never run supplied destructive source setup/load scripts on the existing database.

Submission copies have internal links adjusted; unchanged originals and full supporting artifacts remain in the working project. External assignment files and unselected historical artifacts are named as references rather than shipped as broken links. This package deliberately excludes clinical inputs; a full fresh-environment replay needs an approved source-data and disposable-environment arrangement.

## Explicit outstanding items

The roadmap's indexes-only scratch-copy experiment and full clean-database pipeline reproduction were not completed; no results are invented. A numerical latency budget, off-peak window, recovery/concurrency targets, authoritative historical provider assignments and formal clinical/accounting definitions remain unconfirmed. Historical assignment gaps and nullable/overlap enforcement limits are disclosed. The specifically named roadmap file was unavailable; the attached HealthTech Reporting Layer Lab Phase Plan was read instead. The final quality review distinguishes deliverable readiness from unconditional assessment closure.

See deliverable_manifest.md for every exact local artifact path, and submission_manifest.json for source-to-copy mapping and SHA-256 hashes. No staging, commit, push or remote fetch was performed.
'''
    (DEST/'README.md').write_text(readme,encoding='utf-8')
    records=[{'source':str(src),'submission':str(dst),'sha256':hashlib.sha256(dst.read_bytes()).hexdigest()} for src,dst in mapping.items()]
    (DEST/'submission_manifest.json').write_text(json.dumps(records,indent=2),encoding='utf-8')
    paths=sorted(p for p in DEST.rglob('*') if p.is_file())
    (DEST/'deliverable_manifest.md').write_text('# Exact local submission paths\n\n'+'\n'.join('- `'+str(p)+'`' for p in paths)+'\n',encoding='utf-8')
    print('Packaged',len(records),'reviewed source artifacts into five groups.')


if __name__=='__main__':main()
