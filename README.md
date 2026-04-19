# Surface Geodesic Plotter

Detailed technical documentation for the Mathematica / Wolfram Language surface-route solver included in this repository.

## 1. Project Summary

The `SurfaceGeodesicPlotter` project is a Wolfram Language tool for computing and visualizing a shortest route constrained to an explicit surface of the form:

```wolfram
z = f(x, y)
```

The project provides:

- a reusable Wolfram package: `SurfaceGeodesicPlotter.wl`
- a notebook launcher: `RUN_SurfaceGeodesicPlotter.nb`
- an interactive GUI app: `SurfaceGeodesicPlotterApp[]`
- a programmatic plotting and solving function: `SurfaceGeodesicPlotter[...]`

At a high level, the tool:

1. accepts a surface expression `f(x, y)`
2. accepts two endpoints in the `x-y` domain
3. lifts those points onto the surface
4. numerically approximates a shortest route that stays on the surface
5. renders the surface, the route, and endpoint markers
6. reports the final surface distance and endpoint coordinates

This is not a symbolic differential-geometry solver. It is a practical numerical approximation designed to be usable from a notebook UI.

## 2. Repository Files

The main files for this project are:

- `SurfaceGeodesicPlotter.wl`
  - main Wolfram package
  - contains the public API, numerical solver, validation, rendering, and app UI
- `RUN_SurfaceGeodesicPlotter.nb`
  - notebook launcher
  - loads the package from the same directory and opens the interactive app
- `README.md`
  - short repo overview

## 3. How To Run

### Recommended workflow

Open:

```text
RUN_SurfaceGeodesicPlotter.nb
```

Then evaluate the input cell with `Shift+Enter`.

That notebook runs:

```wolfram
Get[FileNameJoin[{NotebookDirectory[], "SurfaceGeodesicPlotter.wl"}]];
SurfaceGeodesicPlotter`SurfaceGeodesicPlotterApp[]
```

### Manual package loading

If you want to use the package directly:

```wolfram
Get["/absolute/path/to/SurfaceGeodesicPlotter.wl"]
```

Then:

```wolfram
SurfaceGeodesicPlotter`SurfaceGeodesicPlotterApp[]
```

or:

```wolfram
SurfaceGeodesicPlotter`SurfaceGeodesicPlotter[
  Sin[x] Cos[y],
  {x, -3, 3},
  {y, -3, 3},
  {-2, -1.5},
  {2, 1.5}
]
```

## 4. What Problem The Project Solves

Given an explicit surface `z = f(x, y)` and two points `(x1, y1)` and `(x2, y2)` in the domain, the project computes a route that approximately minimizes travel distance along the surface itself.

This matters because the shortest straight segment in 3D space usually does not lie on the surface. The project instead seeks a surface-constrained route.

## 5. Scope and Supported Inputs

### Supported

- explicit surfaces only: `z = f(x, y)`
- real-valued surfaces
- numeric `x` and `y` domain ranges
- numeric endpoints in the `x-y` plane
- smooth or reasonably differentiable surfaces

### Not supported

- implicit surfaces such as `x^2 + y^2 + z^2 = 1`
- parametric surfaces
- surfaces defined using variables other than `x` and `y`
- guaranteed exact geodesics
- formal proofs of global optimality

## 6. Public API

### 6.1 `SurfaceGeodesicPlotter[...]`

Main programmatic interface:

```wolfram
SurfaceGeodesicPlotter[
  f,
  {x, xmin, xmax},
  {y, ymin, ymax},
  {x1, y1},
  {x2, y2},
  opts
]
```

It:

- validates the input
- computes the route
- renders the surface and route
- returns a formatted Wolfram expression suitable for notebook display

### 6.2 `SurfaceGeodesicPlotterApp[]`

Interactive notebook UI.

It exposes the main controls for:

- surface expression
- domain bounds
- endpoints
- solver quality parameters

## 7. Package Options

The package exposes several options through `Options[SurfaceGeodesicPlotter]`.

### Visualization options

| Option | Default | Meaning |
|---|---:|---|
| `AxesLabel` | `Automatic` | Axis labels for the rendered 3D plot |
| `PlotLabel` | `Automatic` | Plot title above the 3D surface |
| `PlotPoints` | `55` | Base surface sampling density for `Plot3D` |
| `MaxRecursion` | `2` | Additional adaptive surface refinement for `Plot3D` |
| `Mesh` | `None` | Surface mesh control; internally the renderer replaces `None` with a readable mesh for UI output |
| `BoxRatios` | `{1,1,0.6}` | Aspect ratio of the 3D box |
| `PlotTheme` | `"Scientific"` | Exposed for compatibility, though the renderer currently applies a custom visual style |
| `ImageSize` | `Large` | Plot image size |
| `PerformanceGoal` | `"Quality"` | Rendering performance/quality tradeoff |
| `PlotRange` | `All` | Range used for display |
| `PlotStyle` | `Directive[Opacity[0.9], ColorData["LakeColors"][0.58]]` | Base surface styling option |
| `RouteStyle` | red thick line directive | Style for the highlighted route |
| `StartPointStyle` | green point directive | Style for point A |
| `EndPointStyle` | blue point directive | Style for point B |

### Numerical solver options

| Option | Default | Meaning |
|---|---:|---|
| `InteriorControlPoints` | `3` | Number of free Bezier interior control points |
| `PathSamples` | `180` | Number of samples used to resample the final route for display and final length estimate |
| `OptimizationSamples` | `40` | Number of samples used in the arc-length objective during optimization |
| `MaxIterations` | `250` | Iteration cap passed to `NMinimize` |

## 8. App UI Controls

The app UI groups inputs into four cards.

### 8.1 Surface

- `f(x, y)`
  - text input
  - must be valid Wolfram syntax
  - examples:
    - `Sin[x] Cos[y]`
    - `x^2 + y^2`
    - `Exp[-0.1 (x^2 + y^2)] Sin[3 x]`

### 8.2 Domain

- `x range`
- `y range`

These define the rectangular `x-y` domain used for:

- endpoint validation
- route control-point constraints
- surface plotting

### 8.3 Endpoints

- `Point A (x, y)`
- `Point B (x, y)`

These are the two endpoints in the domain plane. The app computes the corresponding heights:

```wolfram
z1 = f(x1, y1)
z2 = f(x2, y2)
```

### 8.4 Solver Quality

- `Interior controls`
  - controls route flexibility
  - larger values allow more path bending, but increase optimization difficulty
- `Optimization samples`
  - controls objective approximation fidelity
  - larger values usually improve quality, but make the solve slower
- `Path samples`
  - controls route smoothness in the final display
- `Max iterations`
  - cap for the optimization routine

### 8.5 Buttons

- `Compute Route`
  - parses input
  - validates bounds and endpoints
  - solves the numerical problem
  - renders the output
- `Load Example`
  - resets the app to a known working example

## 9. Mathematical Model

The surface is interpreted as:

```math
r(x,y) = (x, y, f(x,y))
```

The tangent vectors are:

```math
r_x = (1, 0, f_x), \quad r_y = (0, 1, f_y)
```

This induces the first fundamental form:

```math
g =
\begin{pmatrix}
1 + f_x^2 & f_x f_y \\
f_x f_y   & 1 + f_y^2
\end{pmatrix}
```

If the route in parameter space is:

```math
\gamma(t) = (x(t), y(t)), \quad t \in [0,1]
```

then the lifted surface route is:

```math
\Gamma(t) = (x(t), y(t), f(x(t), y(t)))
```

and the arc-length functional becomes:

```math
L = \int_0^1 \sqrt{
x'(t)^2 + y'(t)^2 + \left(f_x x'(t) + f_y y'(t)\right)^2
}\, dt
```

This is the quantity the project minimizes approximately.

## 10. Curve Parameterization

The route is not optimized as a completely free function. Instead, it is approximated by a finite-dimensional Bezier curve in the `x-y` domain.

### Why Bezier / Bernstein basis

The project uses Bernstein polynomials because they provide:

- fixed endpoints
- smooth interpolation
- a compact finite-dimensional parameterization
- easy control through a small set of interior control points

### Construction

The control-point list is:

```wolfram
{startPoint, interiorPoint1, interiorPoint2, ..., endPoint}
```

The code builds:

```wolfram
Sum[BernsteinBasis[n, i, t] controlPoints[[i + 1]], {i, 0, n}]
```

where `n = Length[controlPoints] - 1`.

This means the optimization variables are the interior control points only. The endpoints stay fixed.

## 11. Objective Approximation

The continuous arc-length integral is approximated numerically.

The project uses a trapezoidal rule through:

```wolfram
buildTrapezoidObjective[integrand_, sampleCount_, t_]
```

Algorithm:

1. create `sampleCount` equally spaced `t` values in `[0,1]`
2. evaluate the integrand at those points
3. apply trapezoidal weights
4. sum the weighted values

This produces a deterministic, simple, and fast objective suitable for `NMinimize`.

## 12. Optimization Strategy

The project solves the finite-dimensional problem with:

```wolfram
NMinimize[..., Method -> {"NelderMead", "RandomSeed" -> 1337}]
```

### Why this method

The route objective can be:

- nonlinear
- nonconvex
- difficult to differentiate robustly after substitution and numeric evaluation

`NelderMead` is a practical derivative-free method that behaves reasonably for this moderate-dimensional optimization problem.

### Optimization variables

For `InteriorControlPoints -> k`, the variables are:

```wolfram
{cx[1], cy[1], ..., cx[k], cy[k]}
```

### Constraints

Every control point is constrained to remain inside the rectangular domain:

```wolfram
xmin <= cx[i] <= xmax
ymin <= cy[i] <= ymax
```

This keeps the route parameterization inside the intended plotting area.

## 13. Final Route Reconstruction

After optimization:

1. the Bezier curve is resampled using `PathSamples`
2. each sample point `(x_i, y_i)` is lifted to 3D:
   - `(x_i, y_i, f(x_i, y_i))`
3. the surface route length is recomputed from the 3D points

The final route length shown to the user is therefore a polyline approximation of the optimized path after lifting onto the surface.

## 14. Rendering Pipeline

The rendering step builds two main graphics layers.

### 14.1 Surface layer

Built with `Plot3D`.

Features:

- custom color blend across height
- visible but light mesh
- explicit `x`, `y`, `z` axis labels
- controlled camera angle
- box, ticks, boundary style, and lighting for readability

### 14.2 Route overlay

Built with `Graphics3D`.

Features:

- thick dark under-tube
- brighter inner tube for route visibility
- endpoint spheres
- labeled markers `A` and `B`

This double-layer route styling is intentional. A plain line often looks like it floats above the surface. Using a tube with stronger shading makes the route read as physically sitting on the surface.

## 15. Validation and Error Handling

The project validates input in several stages.

### 15.1 Surface expression parsing

The UI parses the text with:

```wolfram
ToExpression[exprInput, InputForm, HoldComplete]
```

It then normalizes user symbols so typed `x` and `y` match the solver’s internal symbols.

This was added specifically to avoid notebook-context symbol issues.

### 15.2 Variable validation

Only `x` and `y` are allowed as free variables.

Expressions containing other variables such as `z`, `u`, or `t` are rejected.

### 15.3 Domain validation

The project checks:

- both bounds are numeric
- min and max are ordered internally if needed

### 15.4 Endpoint validation

Each endpoint must:

- be a numeric pair
- lie inside the domain rectangle

### 15.5 Height validation

The project evaluates:

```wolfram
f(x1, y1), f(x2, y2)
```

and rejects endpoints if the surface does not return a finite real number.

This catches:

- complex values
- `Indeterminate`
- infinities
- undefined expressions

### 15.6 Derivative validation

The solver computes `D[f, x]` and `D[f, y]`. If that fails, the route is rejected.

### 15.7 Optimization validation

If `NMinimize` does not produce the expected numeric result and variable rules, the app reports an optimization failure instead of returning broken graphics.

## 16. Special Cases

### Identical endpoints

If point A and point B are the same within a small tolerance:

- the route is a single point
- the route length is `0`
- the solver skips optimization

### Zero interior control points

If `InteriorControlPoints -> 0`, the project uses the straight segment in the `x-y` plane, lifts it onto the surface, and computes the resulting surface path length.

This is useful for:

- debugging
- fast previews
- comparing a naive path against optimized paths

## 17. Performance Tuning

The main performance controls are:

- `InteriorControlPoints`
- `OptimizationSamples`
- `PathSamples`
- `MaxIterations`

### Fast settings

Good for experimentation:

- `InteriorControlPoints -> 2`
- `OptimizationSamples -> 24`
- `PathSamples -> 120`
- `MaxIterations -> 120`

### Balanced settings

Default-ish usage:

- `InteriorControlPoints -> 3`
- `OptimizationSamples -> 40`
- `PathSamples -> 180`
- `MaxIterations -> 250`

### Heavier settings

Use for difficult surfaces:

- `InteriorControlPoints -> 4`
- `OptimizationSamples -> 56` or `72`
- `PathSamples -> 240` or `320`
- `MaxIterations -> 400` or `600`

Higher settings help only up to a point. If the surface is extremely oscillatory or very steep, the optimization landscape becomes much harder.

## 18. Known Limitations

This project is intentionally practical, but it has limitations.

### Mathematical limitations

- not an exact geodesic solver
- no global-optimum guarantee
- route family limited by Bezier parameterization
- route quality depends on the number of interior control points

### Surface limitations

- explicit surfaces only
- domain is rectangular in `x-y`
- no obstacles, holes, or excluded regions
- no singularity-aware routing beyond numeric failure checks

### UI limitations

- endpoints are typed manually, not dragged on the surface
- there are no built-in camera presets yet
- there is no export button for route data

## 19. Recommended Test Surfaces

### Moderate

```wolfram
Sin[x] Cos[y]
```

### Curved bowl-like

```wolfram
x^2 + y^2
```

### Oscillatory

```wolfram
Exp[-0.08 (x^2 + y^2)] (Sin[4 x] + Cos[4 y]) + 0.12 Sin[x y]
```

### More difficult nonconvex surface

```wolfram
0.015 (x^2 + y^2)^2 - 0.35 (x^2 + y^2) + 0.6 Sin[2 x] Cos[2 y]
```

## 20. Internal Function Responsibilities

The package is organized into several logical layers.

### Input and validation

- `realFiniteNumberQ`
- `numericRealValue`
- `normalizeInterval`
- `normalizePoint`
- `makeFailure`
- `normalizeExpressionSymbols`
- `parseAppExpression`

### Numerical geometry and optimization

- `bernsteinCurveExpression`
- `buildTrapezoidObjective`
- `pathLengthFromPoints`
- `computeSurfaceGeodesicResult`

### Rendering and UI formatting

- `displayExpressionForUI`
- `routeSummaryPanel`
- `routeOverlay`
- `renderGeodesicResult`
- `uiSectionCard`
- `statusMessagePanel`

### App assembly

- `buildAppResult`
- `SurfaceGeodesicPlotterApp`
