# The deterministic puncta model

This document explains the mathematics the pipeline **actually implements**, stage by stage, with the source file for each. Nothing here is learned from labelled data. Parameters are either measured from the movie or chosen on synthetic data with a known answer.

Notation: $I(\mathbf{x})$ is the raw camera count at pixel $\mathbf{x}=(x,y)$, with $x$ the column, $y$ the row, 1-based. Lengths in the config are in µm and are converted with the pixel size $p$ (µm/px) read from the file.

---

## 1. Why puncta look like Gaussians

A light source much smaller than the wavelength is imaged as the microscope's **point-spread function (PSF)**, a blurred spot whose size is set by diffraction. Near its centre the PSF is well approximated by a 2-D Gaussian (Zhang, Zerubia & Olivo-Marin 2007):

$$
\mathrm{PSF}(\mathbf{x}) \approx A\,\exp\!\left(-\frac{\lVert\mathbf{x}-\mathbf{x}_0\rVert^2}{2\sigma^2}\right),
\qquad \sigma_{\text{PSF}} \approx 0.21\,\frac{\lambda_{\text{em}}}{\mathrm{NA}}
$$

| Symbol | Meaning |
|---|---|
| $A$ | peak brightness above background (counts) |
| $\mathbf{x}_0$ | spot centre |
| $\sigma$ | spot width (standard deviation) |
| $\lambda_{\text{em}}$ | emission wavelength, read from the file (config fallback `puncta.emission_wavelength_nm_if_missing`) |
| NA | objective numerical aperture, read from the file |

For the example movie (524 nm, NA 1.4) this gives σ_PSF = 79 nm = 1.4 px. **Measured puncta are wider**: median σ ≈ 175 nm, about 2.2×, so they are extended assemblies and/or slightly out of focus. The detectors therefore use the measured width, not σ_PSF (§4, §8).
*Code:* `src/pipeline/analysis_context.m` (σ_PSF), `src/pipeline/stage_characterize_data.m` (measured width).

## 2. Camera and photon noise

Each pixel records $N$ photo-electrons, a Poisson count, converted to counts with gain $g$, plus a dark level and read noise. The variance therefore grows linearly with the mean:

$$
\operatorname{Var}[I] = g\,\mathbb{E}[I] + c, \qquad c = \sigma_{\text{read}}^2 - g\,d
$$

where $d$ is the dark level. The gain is **not in the file metadata**, so $g$ and $c$ are **measured from the movie** (photon-transfer method from single frames):
1. Trenches are vertical, so two vertically adjacent pixels see nearly the same true intensity. Half the variance of their difference is the noise variance: $\operatorname{Var}[I_{y+1}-I_y]/2$.
2. Pixel pairs are binned by local mean (Gaussian blur, 3 px). In each bin the variance is estimated robustly: $(1.4826\cdot\mathrm{MAD})^2/2$.
3. A robust straight line through (mean, variance) gives $g$ (slope) and $c$ (intercept).

| | |
|---|---|
| Input | reporter crops of the frames assumed spot-free (`puncta.synthetic.spot_free_frames`) |
| Output | `noiseModel` with `gain`, `offset`, the fit and its $R^2$ (`cache/characterization.mat`) |
| Assumptions | vertical structure is smooth over 1 px; noise is independent between pixels |
| Failure modes | strong vertical intensity gradients bias the variance up; camera-side denoising would bias it down (check that the camera noise filter is off in the inspection report) |
| Code | `src/puncta_detection/estimate_noise_model.m` |

Example movie: $g$ = 25.6 counts/e⁻, $c$ = −976 counts², $R^2$ = 0.998.

## 3. Variance stabilization

Because the noise grows with brightness, a fixed threshold would mean different things in a dark gap and inside a bright cell. The **generalized Anscombe transform** (Murtagh, Starck & Bijaoui 1995) makes the noise standard deviation ≈ 1 everywhere:

$$
z(\mathbf{x}) = \frac{2}{g}\sqrt{\max\!\left(g\,I(\mathbf{x}) + \tfrac{3}{8}g^2 + c,\;0\right)}
$$

$z$ is used **only for detection**. All reported intensities come from the raw $I$. On the example movie the measured SD of $z$ is 0.98–1.02 across the whole intensity range (`reports/02_characterization`).
*Parameter:* `puncta.variance_stabilize` (true/false). *Code:* `src/puncta_detection/stabilize_variance.m`.

## 4. Spot filters (matched filtering and alternatives)

Each detector turns $z$ into a **response** $R(\mathbf{x})$: about 0 on flat or slowly varying background, positive on a spot of width ≈ σ. Six are implemented in `src/puncta_detection/apply_spot_filter.m`.

### 4.1 Gaussian matched filter (`matched`, default)
"Slide a Gaussian template over the image and see where it fits." For a spot of known shape $G$ on a locally constant background $b$, the model in a window $W$ (radius $\lceil 3\sigma\rceil$) is $z = A\,G + b + \text{noise}$. The least-squares estimate of the amplitude $A$ at every position is a correlation with the zero-mean template:

$$
\hat A(\mathbf{x}) = \frac{\sum_{\mathbf{u}\in W} \big(G(\mathbf{u})-\bar G\big)\, z(\mathbf{x}+\mathbf{u})}{\sum_{\mathbf{u}\in W}\big(G(\mathbf{u})-\bar G\big)^2},
\qquad G(\mathbf{u}) = e^{-\lVert\mathbf{u}\rVert^2/2\sigma^2}
$$

Subtracting the template mean $\bar G$ removes the local background inside the filter. For white noise this is the optimal linear detector of a known shape (the matched filter). $R = \hat A$.

### 4.2 Normalized cross-correlation (`ncc`)
The Pearson correlation between the Gaussian template and each image window (`normxcorr2`), in [−1, 1]. It measures *shape* similarity regardless of brightness, so it also responds to dim, noise-shaped bumps.

### 4.3 Laplacian of Gaussian (`log`)
$R = -\sigma^2\,(\nabla^2 G_\sigma * z)$, the scale-normalized LoG (TrackMate's detector). It responds strongly to blobs of radius ≈ σ√2.

### 4.4 Multiscale LoG (`log_multiscale`)
LoG at 0.6σ, σ and 1.6σ. **Each scale is first converted to its own noise units** ((response − median)/robust SD over the image), *then* the per-pixel maximum is taken. Without that step the noisiest (smallest) scale dominates the maximum and the filter fires on pure noise; an automated test checks for this.

### 4.5 Difference of Gaussians (`dog`)
$R = G_\sigma * z - G_{\sigma_b} * z$ with $\sigma_b$ = `puncta.background_sigma_um`. A band-pass approximation of LoG; this was the earlier Python pipeline's detector.

### 4.6 Local background subtraction (`localbg`)
$R = G_{\max(\sigma/2,\,0.5)} * z - \operatorname{median}_{w\times w}(z)$, with $w ≈ 4\sigma_b$: light smoothing minus a median-filtered local background.

| | all filters |
|---|---|
| Input | variance-stabilized crop of one trench, one frame |
| Output | response image |
| Parameters | σ (per method, from the benchmark), $\sigma_b$ |
| Assumptions | roughly round spots of one size per method (except multiscale) |
| Failure modes | spots much larger than σ are split or missed; touching spots merge; cell ends and septa can look blob-like |

## 5. Noise-normalized score and threshold

Spots are rare, so the median and spread of the response within the search mask $M$ (the trench lumen strip) describe the background-only response:

$$
s(\mathbf{x}) = \frac{R(\mathbf{x}) - \operatorname{median}_{M} R}{1.4826\;\operatorname{median}_{M}\big|R - \operatorname{median}_{M} R\big|}
$$

$s$ is the response in robust standard deviations ("noise units"). A detection needs $s \ge T$ (threshold, per method).
*Code:* `src/puncta_detection/detect_puncta.m`.

**How T is chosen:** not by hand. It comes from the synthetic benchmark (§8). An alternative automatic rule, the **elbow** of the spot-count curve (Big-FISH), is implemented in `src/validation/elbow_threshold.m` and evaluated there. It is conservative on this data (high precision, recall 0.31–0.41), so it is reported but not used.

## 6. Local maxima and minimum separation

Candidates are local maxima of $R$ (`imregionalmax`) inside $M$ with $s \ge T$. Sorted from strongest, a candidate is kept only if it is at least $d_{\min}$ (`min_separation_um`, per method) from every stronger kept candidate. Raising $T$ only removes weaker peaks, so this greedy suppression is consistent across thresholds.
*Output:* `row`, `col` (integer crop pixel), `response`, `score`.
*Failure modes:* two puncta closer than $d_{\min}$ become one. In the synthetic test, close pairs are the hardest condition (recall 0.29–0.31 for the best detectors).

## 7. Localization, photometry and Gaussian fit

Each candidate is measured on the **raw** counts $I$ in a window of radius $\lceil 3\sigma\rceil$ (`puncta.fit_window_sigmas`):
- **peak_intensity**: mean of the 3×3 pixels at the peak
- **local_background** $b$: median of an annulus at 3–4.5σ
- **integrated_intensity**: $\sum_{\lVert\mathbf{u}\rVert\le 2.5\sigma} (I-b)$
- **snr**: $(\text{peak} - b)/\sqrt{g\,b + c}$, i.e. peak above background in units of the expected pixel noise there
- **Gaussian fit** (`nlinfit`, 5 parameters): $I(\mathbf{u}) = b_{\text{fit}} + A\,e^{-\lVert\mathbf{u}-\mathbf{u}_0\rVert^2/2\sigma_{\text{fit}}^2}$ → sub-pixel centre, `fit_sigma`, `fit_amplitude`, `fit_integrated` = $2\pi A\sigma_{\text{fit}}^2$, `fit_residual` = RMS residual / expected noise (≈ 1 for a good fit)
- **fit_ok**: converged, $A>0$, $\sigma_{\text{fit}}$ within `fit_sigma_range` × σ, centre within 2 px of the peak

Positions are reported in crop, raw-image and drift-corrected ("registered") coordinates (see [data_dictionary.md](data_dictionary.md)); the fit centre is used when `fit_ok`.
*Code:* `src/puncta_detection/measure_puncta.m`.
*Measured on synthetic data:* mean localization error 0.70 px (fit and peak pixel alike) at the benchmark's SNRs.

## 8. Choosing parameters without manual annotation

### Synthetic ground truth
`src/validation/inject_synthetic_puncta.m` adds Gaussian spots of known position, width and amplitude to **real** frames assumed to be spot-free. Their photons are Poisson: added counts = $g\cdot\text{Poisson}(s/g)$, where $s$ is the expected spot signal. The background keeps its real camera noise, illumination and cell structure. Conditions are mixed into every image:
- SNR 1–12 (log-uniform)
- σ 80–250 nm
- 25% close pairs at 1.5–4σ
- 20% within 3 px of the cell edge
- half the images with a ±15% illumination gradient

Second background type: "model" frames (smoothed real frame + simulated noise), spot-free by construction. Seeds are fixed (`puncta.synthetic.seed`).

### Calibration vs test
Reporter trenches alternate between the **calibration** split (parameter choice) and the **test** split (evaluation only), with different seeds. A detection is correct if it is one-to-one matched (`matchpairs`, minimum total distance) to a true spot within 150 nm (`src/validation/match_detections.m`).

### Selection rule
For each detector, search σ (`parameter_grid.sigma_factors` × measured width) × $d_{\min}$ × $T$. Among settings that fire at most `max_false_per_100um2_cell` times per 100 µm² of cell in the untouched calibration spot-free frames, take the highest calibration **F1**:

$$
\text{precision}=\frac{TP}{TP+FP},\quad \text{recall}=\frac{TP}{TP+FN},\quad F_1=\frac{2\,TP}{2\,TP+FP+FN}
$$

F1 alone picked thresholds that fired on noise along long filaments, hence the cap. The rule prefers fewer false detections over finding the most spots.
*Code:* `src/pipeline/stage_benchmark_detectors.m`; result: `cache/tuned_parameters.json`.

**This is synthetic validation.** It measures how well a detector recovers Gaussian spots of known shape in this movie's real noise. It is **not** evidence that the detector agrees with a biologist about what a punctum is (§11).

## 9. Assignment of puncta to cells

**Not implemented at the level of individual cells** (no segmentation or tracking yet). The implemented step assigns each spot to its **trench** and flags it `in_cell` if it lies in the reporter-bright cell region (`src/puncta_detection/find_cell_region.m`). A pixel is in that region if its smoothed reporter (Gaussian, 3 px) is:
- above the Otsu level of the lumen strip, **and**
- at least `puncta.cell_min_above_wall_counts` above the PDMS-wall background beside the trench.

The second condition stops Otsu from splitting an empty trench into "cell" and "gap". Regions under 200 px are discarded.
*Failure modes:* several cells in one trench are pooled. After lysis, a cluster of bright debris can pass both conditions and be counted as "in cell" (known issue). Cells dimmer than the wall threshold are missed.

## 10. Temporal consistency and provisional onset

- **Persistence** (`src/event_analysis/link_puncta_in_time.m`): a spot is `persistent` if a spot of the same trench lies within `temporal_link_um` in the previous or next frame, in drift-corrected coordinates. One-frame-only spots are **flagged, never deleted**. Spots are not given track IDs.
- **Onset** (`src/event_analysis/find_assembly_onset.m`): the first frame of the first run of ≥ `onset.min_consecutive_frames` frames that each have ≥ `onset.min_spots` in-cell spots. **Provisional**: the biological definition of assembly onset has not been agreed.
- **Flags** (`stage_detect_puncta.m`): `flag_intermittent` (spots in a frame but in neither neighbour), `flag_cell_signal_lost` (cell area drops below half of the previous frame's). The latter can mean lysis, the cell being washed out, or a detection problem, so it is **not** classified.

## 11. Minimizing manual annotation, and what remains manual

| Strategy | Implemented as | Replaces |
|---|---|---|
| Physical model of a spot | Gaussian template, width from the data | hand-drawn examples |
| Measured noise model | photon-transfer fit + variance stabilization | hand-tuned thresholds per brightness |
| Synthetic ground truth | injection into real frames, calibration/test split | labelled training data |
| Stand-in negative control | detection-rate cap on assumed spot-free frames | a no-phage control movie (none available) |
| Agreement between detectors and over time | `n_other_methods_agree`, `persistent` | confidence labels |
| Uncertainty-based review | `stage_build_review_queue` + `review_puncta`: ~70 targeted cases instead of whole movies | full-movie annotation |

What still needs people:
1. Defining the biology: what is a punctum, and what is onset.
2. Reviewing the queue. The **validation** split (40 random windows) must never be used for tuning; it is the only real-data accuracy measurement this design allows.
3. A real negative control, when one exists.

Until (2) is done, all real-data puncta calls are **unvalidated predictions**.
