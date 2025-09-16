# To accommodate 'Unknown' values
patient_cohort$tstage <- NA # T stage
patient_cohort$met <- NA # Nodal metastasis
patient_cohort$metastatic <- NA # Metastatic cancer

## 1999-2003
# https://seer.cancer.gov/archive/manuals/EOD10Dig.pub.pdf page 136
patient_cohort <- patient_cohort %>%
  mutate(
    
    # Primary tumor clinical stage
    tstage = case_when(
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 == 0 ~ 'In situ', 
      # 00 IN SITU: Noninvasive; intraepithelial
      # Blanks were also coded to 0 but should have been removed after excluding registries with no staging info
      
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 10 & eod_10_extent_1988_2003 <= 19 ~ '1', 
      # 10 Number of foci or % of involved tissue not | specified (A, NOS)
      # 13 Incidental histologic finding in 5% or less of tissue | resected (T1a)
      # 14 Incidental histologic finding in more than 5% of tissue | resected (T1b)
      # 15 Tumor identified by needle bx, e.g., for elevated | PSA (T1c)
      
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 20 & eod_10_extent_1988_2003 <= 22 ~ '2x', 
      # 20 Involvement of one lobe, NOS (B) (T2a)
      
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 == 23 ~ '2y', 
      # 23 More than one lobe involved (B) (T2b)
      
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 24 & eod_10_extent_1988_2003 <= 39 ~ '2z', 
      # 24 Clinically apparent tumor confined to prostate, | NOS (Stage B, NOS) (T2, NOS)
      # 30 Localized, NOS; confined to prostate, NOS | Intracapsular involvement only; | not stated if Stage A or B, T1 or T2
      # 31 Into prostatic apex/arising in prostatic apex, NOS
      # 33 Arising in prostatic apex
      # 34 Extending into prostatic apex
      
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 40 & eod_10_extent_1988_2003 <= 49 ~ '3', 
      # 41 Extension to periprostatic tissue (C1): | Extracapsular extension (beyond prostatic capsule), | NOS | Through capsule, NOS
      # 42 Unilateral extracapsular extension (T3a)
      # 43 Bilateral extracapsular extension (T3a)
      # 45 Extension to seminal vesicle(s) (C2) (T3b)
      # 49 Periprostatic extension, NOS | (Unknown if seminal vesicle(s) involved) | (C, NOS; T3, NOS)
      
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 50 & eod_10_extent_1988_2003 <= 60 ~ '4', 
      # 50 Extension to or fixation to adjacent structures | other than seminal vesicles (T4): | Rectovesical (Denonvillier’s) fascia | Bladder, NOS | Ureter(s) | Fixation, NOS | Extension to/fixation to bladder | neck | Rectum; external sphincter | Levator muscles | Skeletal muscle, NOS
      # 60 Extension to or fixation to: | Pelvic wall or pelvic bone
      
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 61 & eod_10_extent_1988_2003 <= 89 ~ '4', 
      # 70 FURTHER extension to bone, soft tissue or | other organs (D2)
      # 85 Metastasis (D2); D, not further specified
      
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 90 ~ 'Unknown', 
      # 90 UNKNOWN if extension or metastasis
      
      TRUE ~ tstage
    ),
    
    # Lymph node involvement
    met = case_when(
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_nodes_1988_2003 >= 1 & eod_10_nodes_1988_2003 <= 8 ~ '1', 
      # REGIONAL Lymph Nodes
      # 1 Single lymph node <2 cm
      # 2 Single lymph node >2-5 cm OR | multiple nodes, none greater than 5 cm
      # 3 Lymph node(s), at least one >5 cm
      # 5 Regional nodes, NOS
      
      # DISTANT Lymph Nodes
      # 6 Aortic (para-, peri-, lateral, lumbar) | Retroperitoneal, NOS | Common iliac | Inguinal, superficial (femoral) and/or deep
      # 7 Other than above
      
      # 8 Lymph Nodes, NOS
      
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 ~ '0', 
      # 0 No lymph node involvement
      
      TRUE ~ met
      # 9 UNKNOWN; not stated
    ),
    
    metastatic = case_when(
      # There is no eod_10_metastasis variable, so we use extension variable to determine
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 == 0 ~ '0', 
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 10 & eod_10_extent_1988_2003 <= 19 ~ '0', 
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 20 & eod_10_extent_1988_2003 <= 22 ~ '0', 
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 == 23 ~ '0', 
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 24 & eod_10_extent_1988_2003 <= 39 ~ '0', 
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 40 & eod_10_extent_1988_2003 <= 49 ~ '0', 
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 50 & eod_10_extent_1988_2003 <= 60 ~ '0', 
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 61 & eod_10_extent_1988_2003 <= 85 ~ '1', 
      year_of_diagnosis >= 1999 & year_of_diagnosis <= 2003 & eod_10_extent_1988_2003 >= 90 ~ 'Unknown', 
      TRUE ~ metastatic
    )
  )

## 2004-2015
# https://staging.seer.cancer.gov/cs/input/02.05.50/prostate/extension/?breadcrumbs=(~schema_list~),(~view_schema~,~prostate~) 
# https://staging.seer.cancer.gov/cs/input/02.05.50/prostate/nodes/?breadcrumbs=(~schema_list~),(~view_schema~,~prostate~)
# https://staging.seer.cancer.gov/cs/input/02.05.50/prostate/mets/?breadcrumbs=(~schema_list~),(~view_schema~,~prostate~) 
# NOTE: easiest way to locate data dictionary for SEER fields is to use the SEER staging assistant tool, search by NAACCR Item # on Google
patient_cohort <- patient_cohort %>%
  mutate(
    
    # Primary tumor clinical stage
    tstage = case_when(
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_extension_2004_2015 == 0 ~ 'In situ',
      # 000 In situ, intraepithelial, noninvasive
      # Blanks were also coded to 0 but should have been removed after excluding registries with no staging info
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_extension_2004_2015 >= 100 & cs_extension_2004_2015 <= 199 ~ '1',
      # 000 In situ, intraepithelial, noninvasive
      # 100 Incidental histologic finding (for example, on TURP), number of foci or percent of involved tissue not specified (clinically inapparent)
      # 130 Incidental histologic finding (for example, on TURP) in 5 percent or less of tissue resected (clinically inapparent)
      # 140 Incidental histologic finding (for example, on TURP) in more than 5 percent of tissue resected (clinically inapparent)
      # 150 Tumor identified by needle biopsy (clinically inapparent)
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_extension_2004_2015 >= 200 & cs_extension_2004_2015 <= 229 ~ '2x',
      # 200 Involvement in one lobe/side, NOS
      # 210 Involves one half of one lobe/side or less
      # 220 Involves more than one half of one lobe/side, but not both lobes/sides
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_extension_2004_2015 >= 230 & cs_extension_2004_2015 <= 239 ~ '2y',
      # 230 Involves both lobes/sides
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_extension_2004_2015 >= 240 & cs_extension_2004_2015 <= 399 ~ '2z',
      # 240 Clinically apparent tumor confined to prostate, NOS
      # 300 Localized, NOS
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_extension_2004_2015 >= 400 & cs_extension_2004_2015 <= 499 ~ '3',
      # 410 Extension to periprostatic tissue
      # 420 Unilateral extracapsular extension
      # 430 Bilateral extracapsular extension
      # 440 Microscopic bladder neck involvement
      # 445 Stated as T3a with no other information on extension
      # 450 Extension to seminal vesicle(s)
      # 470 Extension to seminal vesicle(s) plus microscopic bladder neck involvement
      # 490 Periprostatic extension, NOS
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_extension_2004_2015 >= 500 & cs_extension_2004_2015 <= 899 ~ '4',
      # 500 Extension to or fixation to adjacent structures other than seminal vesicles:
      # 510 Extraprostatic urethra (membranous urethra)
      # 520 Levator muscles
      # 600 Extension to or fixation to pelvic wall or pelvic bone
      ## 700 Further contiguous extension including: Bone Other organs Penis Sigmoid colon Soft tissue other than periprostatic
      ## 750 Stated as T4 with no other information on extension
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_extension_2004_2015 >= 900 & cs_extension_2004_2015 <= 950 ~ '0',
      ## 950 No evidence of primary tumor
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_extension_2004_2015 >= 951  ~ 'Unknown',
      # 999 Unknown; extension not stated
      
      TRUE ~ tstage
    ),
    
    # Lymph node involvement
    met = case_when(
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_lymph_nodes_2004_2015 >= 0 & cs_lymph_nodes_2004_2015 <= 99 ~ '0',
      # 000 No regional lymph node involvement
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_lymph_nodes_2004_2015 >= 100 & cs_lymph_nodes_2004_2015 <= 800 ~ '1',
      # 100 Regional nodes, including contralateral or bilateral lymph nodes
      # 800 Lymph nodes, NOS
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_lymph_nodes_2004_2015 >= 988 & cs_lymph_nodes_2004_2015 <= 999 ~ 'Unknown',
      # 999 Unknown; regional lymph nodes not stated Regional lymph nodes cannot be assessed Not documented in patient record
      # 988 not in data dictionary but n=2
      
      TRUE ~ met
    ),
    
    metastatic = case_when(
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_extension_2004_2015 >= 610 & cs_extension_2004_2015 <= 749 ~ '1',
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_mets_at_dx_2004_2015 %in% c(0) ~ '0',
      # 0 No metastases 
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & cs_mets_at_dx_2004_2015 %in% c(11, 12, 20, 30, 35, 38, 40, 45, 50, 55, 58, 60) ~ '1',
      # 11 Distant lymph node(s): Common iliac
      # 12 Distant lymph node(s): Aortic, NOS: Lateral (lumbar), Para-aortic, Periaortic, Cervical, Inguinal, NOS: Deep, NOS: Node of Cloquet or Rosenmuller (highest deep inguinal), Superficial (femoral), Retroperitoneal, NOS, Scalene (inferior deep cervical), Supraclavicular (transverse cervical), Distant lymph node(s), NOS
      # 20 Stated as M1a with no other information on distant metastasis
      # 30 Metastasis in bone(s)
      # 35 30 + (11 or 12) Metastasis in bone(s) plus distant lymph node(s)
      # 38 Stated as M1b with no other information on distant metastasis
      # 40 Distant metastasis, other than distant lymph nodes or bone(s), Carcinomatosis
      # 45 OBSOLETE DATA CONVERTED V0200 See code 60, Distant metastasis, NOS, Stage D2, NOS
      # 50 40 + (11 or 12) Distant metastasis other than bone(s) plus distant lymph node(s)
      # 55 40 + (30 or 35) Distant metastasis other than distant lymph node(s) plus bone(s) OR Distant metastasis plus distant lymph nodes and bone(s)
      # 58 Stated as M1c with no other information on distant metastasis
      # 60 Distant metastasis, NOS, Stated as M1 [NOS] with no other information on distant metastasis
      
      year_of_diagnosis >= 2004 & year_of_diagnosis <= 2015 & (cs_mets_at_dx_2004_2015 == 99 | cs_mets_at_dx_2004_2015 == 98) ~ 'Unknown',
      # 99 Unknown; distant metastasis not stated, Distant metastasis cannot be assessed, Not documented in patient record
      # 98 as above not specified in data dictionary but will classify as 'Unknown'
      
      TRUE ~ metastatic
    )
  )

## 2016-2017
# https://staging.seer.cancer.gov/tnm/schema/1.0/prostate/?breadcrumbs=(~schema_list~)
patient_cohort <- patient_cohort %>%
  mutate(
    # We will exclude pathological staging information because this would not be known at diagnosis in our target trial framework... 
    
    tstage = case_when(
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_t_2016 %in% c('88', 'cX', '') ~ 'Unknown', # Exclude 'pX'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_t_2016 %in% c('c0') ~ '0', # Exclude 'p0'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_t_2016 %in% c('c1', 'c1A', 'c1B', 'c1C') ~ '1', # Exclude 'p1', 'p1A', 'p1B', 'p1C'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_t_2016 %in% c('c2A') ~ '2x', # Exclude 'p2A'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_t_2016 %in% c('c2B') ~ '2y', # Exclude 'p2B'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_t_2016 %in% c('c2C', 'c2') ~ '2z', # Exclude 'p2', 'p2C'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_t_2016 %in% c('c3', 'c3A', 'c3B', 'c3C') ~ '3', # Exclude 'p3', 'p3A', 'p3B', 'p3C'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_t_2016 %in% c('c4', 'c4A', 'c4B') ~ '4', # Exclude 'p4', 'p4A', 'p4B', 'p4D'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_t_2016 %in% c('pX', 'p0', 
                                                                                                  'p1', 'p1A', 'p1B', 'p1C', 
                                                                                                  'p2A', 'p2B', 'p2', 'p2C', 
                                                                                                  'p3', 'p3A', 'p3B', 'p3C', 
                                                                                                  'p4', 'p4A', 'p4B', 'p4D') ~ 'Pathological stage',
      TRUE ~ tstage
    ),
    
    met = case_when(
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_n_2016 %in% c('88', 'cX', '') ~ 'Unknown',
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_n_2016 %in% c('c0') ~ '0', # Exclude 'p0'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_n_2016 %in% c('c1') ~ '1', # Exclude 'p1'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_n_2016 %in% c('p0', 'p1', 'pX') ~ 'Pathological stage',
      TRUE ~ met
    ),
    
    metastatic = case_when(
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_t_2016 %in% c('c4B') ~ '1', # Exclude 'p4B', 'p4D'
      
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_m_2016 == '88' ~ 'Unknown',
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_m_2016 %in% c('c1', 'c1A', 'c1B', 'c1C') ~ '1', # Exclude 'p1', 'p1A', 'p1B', 'p1C'
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_m_2016 %in% c('c0', '') ~ '0',
      year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & derived_seer_combined_m_2016 %in% c('p1', 'p1A', 'p1B', 'p1C') ~ 'Pathological stage',
      # '' blanks assume this is no metastasis
      
      ## Redundant
      # year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & mets_at_dx_distant_ln_2016 == 1 ~ 1,
      # year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & mets_at_dx_other_2016 %in% c(1, 2) ~ 1,
      # year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & seer_combined_mets_at_dx_bone_2010 == 1 ~ 1,
      # year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & seer_combined_mets_at_dx_brain_2010 == 1 ~ 1,
      # year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & seer_combined_mets_at_dx_liver_2010 == 1 ~ 1,
      # year_of_diagnosis >= 2016 & year_of_diagnosis <= 2017 & seer_combined_mets_at_dx_lung_2010 == 1 ~ 1,
      TRUE ~ metastatic
    )
  ) 