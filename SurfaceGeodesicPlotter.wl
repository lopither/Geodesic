BeginPackage["SurfaceGeodesicPlotter`"]

SurfaceGeodesicPlotter::usage =
  "SurfaceGeodesicPlotter[f, {x, xmin, xmax}, {y, ymin, ymax}, {x1, y1}, {x2, y2}] plots the explicit surface z = f(x, y), computes a numerically approximated shortest route constrained to the surface, and returns the plot with a compact route summary.";

SurfaceGeodesicPlotterApp::usage =
  "SurfaceGeodesicPlotterApp[] opens an interactive Mathematica app for explicit surfaces z = f(x, y) and surface-constrained route finding between two x,y points.";

InteriorControlPoints::usage =
  "InteriorControlPoints controls how many free Bezier control points are optimized between the two endpoints.";

PathSamples::usage =
  "PathSamples controls how densely the optimized route is resampled for display and final length estimation.";

OptimizationSamples::usage =
  "OptimizationSamples controls how many quadrature samples are used inside the numerical route-length objective.";

RouteStyle::usage =
  "RouteStyle specifies the Graphics3D style used for the highlighted surface route.";

StartPointStyle::usage =
  "StartPointStyle specifies the Graphics3D style used for the starting point marker.";

EndPointStyle::usage =
  "EndPointStyle specifies the Graphics3D style used for the ending point marker.";

Begin["`Private`"]

SurfaceGeodesicPlotter::fail = "`1`";

surfacePlotBaseOptions = DeleteCases[
  Options[Plot3D],
  HoldPattern[
    (AxesLabel | PlotLabel | PlotPoints | MaxRecursion | Mesh | BoxRatios |
      PlotTheme | ImageSize | PerformanceGoal | PlotRange | PlotStyle) -> _
  ]
];

Options[SurfaceGeodesicPlotter] = Join[
  surfacePlotBaseOptions,
  {
    AxesLabel -> Automatic,
    PlotLabel -> Automatic,
    PlotPoints -> 55,
    MaxRecursion -> 2,
    Mesh -> None,
    BoxRatios -> {1, 1, 0.6},
    PlotTheme -> "Scientific",
    ImageSize -> Large,
    PerformanceGoal -> "Quality",
    PlotRange -> All,
    PlotStyle -> Directive[Opacity[0.9], ColorData["LakeColors"][0.58]],
    InteriorControlPoints -> 3,
    PathSamples -> 180,
    OptimizationSamples -> 40,
    MaxIterations -> 250,
    RouteStyle -> Directive[RGBColor[0.86, 0.19, 0.16], AbsoluteThickness[5]],
    StartPointStyle -> Directive[RGBColor[0.13, 0.62, 0.29], PointSize[0.024]],
    EndPointStyle -> Directive[RGBColor[0.12, 0.35, 0.94], PointSize[0.024]]
  }
];

ClearAll[
  realFiniteNumberQ,
  numericRealValue,
  normalizeInterval,
  normalizePoint,
  makeFailure,
  formatNumber,
  formatPoint,
  normalizeExpressionSymbols,
  displayExpressionForUI,
  uiSectionCard,
  statusMessagePanel,
  routeRadiusForResult,
  bernsteinCurveExpression,
  buildTrapezoidObjective,
  pathLengthFromPoints,
  routeSummaryPanel,
  routeOverlay,
  renderGeodesicResult,
  computeSurfaceGeodesicResult,
  parseAppExpression,
  buildAppResult
];

realFiniteNumberQ[value_] := Module[{n = Quiet @ Check[N[value], $Failed]},
  TrueQ[
    NumericQ[n] &&
    FreeQ[n, Indeterminate | ComplexInfinity | DirectedInfinity[_] | Undefined] &&
    Chop[Im[n]] == 0
  ]
];

numericRealValue[value_] := Module[{n = Quiet @ Check[N[value], $Failed]},
  If[realFiniteNumberQ[n], Re[n], $Failed]
];

normalizeInterval[min_, max_, label_] := Module[{bounds = Quiet @ Check[N @ {min, max}, $Failed]},
  If[
    bounds === $Failed || !MatchQ[bounds, {_?NumericQ, _?NumericQ}],
    makeFailure["InvalidDomain", label <> " bounds must be numeric."],
    {Min[bounds[[1]], bounds[[2]]], Max[bounds[[1]], bounds[[2]]]}
  ]
];

normalizePoint[point_, label_, {xMin_, xMax_}, {yMin_, yMax_}] := Module[{coords = Quiet @ Check[N @ point, $Failed]},
  Which[
    coords === $Failed || !MatchQ[coords, {_?NumericQ, _?NumericQ}],
      makeFailure["InvalidPoint", label <> " must be a numeric pair {x, y}."],
    coords[[1]] < xMin || coords[[1]] > xMax || coords[[2]] < yMin || coords[[2]] > yMax,
      makeFailure[
        "PointOutsideDomain",
        label <> " must lie inside the plotting domain. Received " <> formatPoint[coords] <> "."
      ],
    True,
      coords
  ]
];

makeFailure[tag_, message_] := Failure[tag, <|"MessageText" -> message|>];

formatNumber[value_] := ToString[
  NumberForm[N[value], {Infinity, 6}, NumberPadding -> {"", "0"}, ExponentFunction -> (Null &)],
  OutputForm
];

formatPoint[point_List] := "{" <> StringRiffle[formatNumber /@ point, ", "] <> "}";

normalizeExpressionSymbols[expr_, xSymbol_Symbol, ySymbol_Symbol] := expr /. {
  s_Symbol /; Context[Unevaluated[s]] =!= "System`" && SymbolName[Unevaluated[s]] === "x" :> xSymbol,
  s_Symbol /; Context[Unevaluated[s]] =!= "System`" && SymbolName[Unevaluated[s]] === "y" :> ySymbol
};

displayExpressionForUI[expr_, xSymbol_Symbol, ySymbol_Symbol] := Module[{cleanExpr},
  cleanExpr = expr /. {xSymbol -> x, ySymbol -> y};
  TraditionalForm[HoldForm[cleanExpr]]
];

uiSectionCard[title_, content_] := Framed[
  Column[
    {
      Style[title, 12, Bold, RGBColor[0.11, 0.16, 0.26]],
      content
    },
    Spacings -> 0.8
  ],
  Background -> White,
  FrameStyle -> Directive[RGBColor[0.84, 0.88, 0.94]],
  RoundingRadius -> 10,
  FrameMargins -> {{12, 12}, {10, 10}}
];

statusMessagePanel[text_, tone_ : "neutral"] := Module[
  {colors},
  colors = Switch[
    tone,
    "error",
      <|"bg" -> RGBColor[0.99, 0.94, 0.94], "frame" -> RGBColor[0.86, 0.56, 0.56], "text" -> RGBColor[0.58, 0.11, 0.11]|>,
    "success",
      <|"bg" -> RGBColor[0.94, 0.98, 0.95], "frame" -> RGBColor[0.56, 0.78, 0.62], "text" -> RGBColor[0.11, 0.38, 0.18]|>,
    _,
      <|"bg" -> RGBColor[0.96, 0.98, 1.00], "frame" -> RGBColor[0.70, 0.80, 0.92], "text" -> RGBColor[0.18, 0.26, 0.36]|>
  ];
  Framed[
    Style[text, 12, colors["text"]],
    Background -> colors["bg"],
    FrameStyle -> colors["frame"],
    RoundingRadius -> 10,
    FrameMargins -> {{12, 12}, {10, 10}}
  ]
];

routeRadiusForResult[result_Association] := Module[
  {pts = result["RoutePoints3D"], extents},
  extents = Max /@ Transpose[pts] - Min /@ Transpose[pts];
  Max[0.03, 0.0105 Max[extents]]
];

bernsteinCurveExpression[controlPoints_List, t_] := Module[{degree = Length[controlPoints] - 1},
  Sum[BernsteinBasis[degree, i, t] controlPoints[[i + 1]], {i, 0, degree}]
];

buildTrapezoidObjective[integrand_, sampleCount_Integer?Positive, t_Symbol] := Module[
  {count, sampleTs, weights, dt},
  count = Max[4, sampleCount];
  sampleTs = N @ Subdivide[0, 1, count - 1];
  weights = Join[{1/2}, ConstantArray[1, count - 2], {1/2}];
  dt = N[1/(count - 1)];
  dt * Total[MapThread[#1 * (integrand /. t -> #2) &, {weights, sampleTs}]]
];

pathLengthFromPoints[points_List] /; Length[points] <= 1 := 0.;

pathLengthFromPoints[points_List] := N @ Total[Norm /@ Differences[points]];

routeSummaryPanel[result_Association] := Framed[
  Column[
    {
      Style["Route Summary", 13, Bold, RGBColor[0.11, 0.16, 0.26]],
      Framed[
        Column[
          {
            Style["Surface distance", 10, RGBColor[0.40, 0.45, 0.54]],
            Style[formatNumber[result["RouteLength"]], 20, Bold, RGBColor[0.83, 0.22, 0.18]]
          },
          Spacings -> 0.2
        ],
        Background -> RGBColor[0.995, 0.97, 0.95],
        FrameStyle -> RGBColor[0.95, 0.85, 0.80],
        RoundingRadius -> 8,
        FrameMargins -> {{10, 10}, {8, 8}}
      ],
      Grid[
        {
          {Style["Start point (x, y, z)", Bold, RGBColor[0.18, 0.22, 0.30]], formatPoint[result["StartPoint3D"]]},
          {Style["End point (x, y, z)", Bold, RGBColor[0.18, 0.22, 0.30]], formatPoint[result["EndPoint3D"]]},
          {Style["Interior controls", Bold, RGBColor[0.18, 0.22, 0.30]], ToString[result["InteriorControlPoints"]]},
          {Style["Rendered path samples", Bold, RGBColor[0.18, 0.22, 0.30]], ToString[result["PathSamples"]]}
        },
        Alignment -> Left,
        BaseStyle -> {FontColor -> RGBColor[0.22, 0.26, 0.34], FontSize -> 11},
        Spacings -> {1.2, 0.7}
      ]
    },
    Spacings -> 0.9
  ],
  FrameStyle -> Directive[RGBColor[0.84, 0.88, 0.94]],
  Background -> RGBColor[0.985, 0.989, 0.996],
  RoundingRadius -> 10,
  FrameMargins -> {{12, 12}, {12, 12}}
];

routeOverlay[result_Association, routeStyle_, startStyle_, endStyle_] := Module[
  {
    routePoints = result["RoutePoints3D"],
    startPoint = result["StartPoint3D"],
    endPoint = result["EndPoint3D"],
    routeRadius
  },
  routeRadius = routeRadiusForResult[result];
  Graphics3D[
    {
      If[
        Length[routePoints] > 1,
        {
          Directive[RGBColor[0.24, 0.06, 0.05], Opacity[0.82]],
          Tube[routePoints, 1.55 routeRadius],
          Directive[Glow[RGBColor[0.94, 0.28, 0.20]], routeStyle],
          Tube[routePoints, routeRadius]
        },
        Nothing
      ],
      {
        Glow[RGBColor[0.18, 0.74, 0.30]],
        startStyle,
        Sphere[startPoint, 1.9 routeRadius]
      },
      {
        Glow[RGBColor[0.17, 0.35, 0.95]],
        endStyle,
        Sphere[endPoint, 1.9 routeRadius]
      },
      Text[
        Style["A", 13, Bold, White, Background -> RGBColor[0.16, 0.60, 0.24]],
        startPoint,
        {-1.0, -1.2}
      ],
      Text[
        Style["B", 13, Bold, White, Background -> RGBColor[0.15, 0.34, 0.90]],
        endPoint,
        {1.0, 1.2}
      ]
    },
    Boxed -> False
  ]
];

renderGeodesicResult[result_Association, f_, xSymbol_Symbol, ySymbol_Symbol, opts : OptionsPattern[SurfaceGeodesicPlotter]] :=
  Module[
    {
      xBounds = result["XBounds"],
      yBounds = result["YBounds"],
      surfacePlot,
      overlay,
      plotLabel,
      axesLabel,
      meshSetting,
      displayExpr
    },
    displayExpr = displayExpressionForUI[f, xSymbol, ySymbol];
    plotLabel = Replace[
      OptionValue[PlotLabel],
      Automatic :> Column[
        {
          Style["Surface Geodesic Route", 15, Bold, RGBColor[0.12, 0.14, 0.18]],
          Pane[
            Style[Row[{"z = ", displayExpr}], 11, RGBColor[0.25, 0.28, 0.34]],
            ImageSize -> 500,
            Alignment -> Center,
            Scrollbars -> False
          ]
        },
        Alignment -> Center,
        Spacings -> 0.15
      ]
    ];
    axesLabel = Replace[
      OptionValue[AxesLabel],
      Automatic :> {
        Style["x", 12, Bold, RGBColor[0.18, 0.21, 0.28]],
        Style["y", 12, Bold, RGBColor[0.18, 0.21, 0.28]],
        Style["z", 12, Bold, RGBColor[0.18, 0.21, 0.28]]
      }
    ];
    meshSetting = Replace[OptionValue[Mesh], None -> 14];

    surfacePlot = Plot3D[
      Evaluate[f],
      {xSymbol, xBounds[[1]], xBounds[[2]]},
      {ySymbol, yBounds[[1]], yBounds[[2]]},
      PlotLabel -> plotLabel,
      AxesLabel -> axesLabel,
      PlotPoints -> OptionValue[PlotPoints],
      MaxRecursion -> OptionValue[MaxRecursion],
      Mesh -> meshSetting,
      MeshStyle -> Directive[Opacity[0.16], RGBColor[0.18, 0.22, 0.28]],
      BoxRatios -> OptionValue[BoxRatios],
      PlotTheme -> None,
      ImageSize -> OptionValue[ImageSize],
      PerformanceGoal -> OptionValue[PerformanceGoal],
      PlotRange -> OptionValue[PlotRange],
      PlotStyle -> Directive[Opacity[0.88], Specularity[White, 18]],
      ColorFunction -> Function[
        {xr, yr, zr},
        Blend[
          {
            RGBColor[0.31, 0.41, 0.72],
            RGBColor[0.72, 0.82, 0.96],
            RGBColor[0.93, 0.79, 0.67]
          },
          zr
        ]
      ],
      ColorFunctionScaling -> True,
      BoundaryStyle -> Directive[Opacity[0.40], RGBColor[0.15, 0.18, 0.22]],
      Boxed -> True,
      Axes -> True,
      LabelStyle -> Directive[RGBColor[0.20, 0.23, 0.30], 11, Bold],
      TicksStyle -> Directive[RGBColor[0.50, 0.52, 0.58], 10],
      Background -> White,
      BoxStyle -> Directive[RGBColor[0.86, 0.88, 0.92]],
      Lighting -> {
        {"Ambient", RGBColor[0.48, 0.50, 0.56]},
        {"Directional", White, ImageScaled[{1.2, -0.8, 2.4}]},
        {"Directional", RGBColor[0.72, 0.78, 0.92], ImageScaled[{-1.5, -0.8, 2.0}]}
      },
      Evaluate @ FilterRules[{opts}, surfacePlotBaseOptions]
    ];

    overlay = routeOverlay[
      result,
      OptionValue[RouteStyle],
      OptionValue[StartPointStyle],
      OptionValue[EndPointStyle]
    ];

    Column[
      {
        Show[
          surfacePlot,
          overlay,
          PlotRange -> All,
          SphericalRegion -> True,
          ViewPoint -> {1.75, -2.35, 1.25},
          ViewVertical -> {0, 0, 1},
          ImagePadding -> {{18, 18}, {14, 28}}
        ],
        routeSummaryPanel[result]
      },
      Spacings -> 1.0
    ]
  ];

computeSurfaceGeodesicResult[
  f_,
  {xSymbol_Symbol, xMinRaw_, xMaxRaw_},
  {ySymbol_Symbol, yMinRaw_, yMaxRaw_},
  startRaw_,
  endRaw_,
  opts : OptionsPattern[SurfaceGeodesicPlotter]
] := Module[
  {
    xBounds,
    yBounds,
    startPoint,
    endPoint,
    startZ,
    endZ,
    interiorCount,
    optimizationSamples,
    pathSamples,
    maxIterations,
    samePointQ,
    start3D,
    end3D,
    fx,
    fy,
    controlVars,
    controlPoints,
    curve,
    velocity,
    t,
    integrand,
    objective,
    constraints,
    optimizationResult,
    rules,
    renderTs,
    routePoints2D,
    routePoints3D,
    length,
    directCurve
  },
  xBounds = normalizeInterval[xMinRaw, xMaxRaw, ToString[xSymbol, InputForm]];
  If[FailureQ[xBounds], Return[xBounds]];

  yBounds = normalizeInterval[yMinRaw, yMaxRaw, ToString[ySymbol, InputForm]];
  If[FailureQ[yBounds], Return[yBounds]];

  startPoint = normalizePoint[startRaw, "Point A", xBounds, yBounds];
  If[FailureQ[startPoint], Return[startPoint]];

  endPoint = normalizePoint[endRaw, "Point B", xBounds, yBounds];
  If[FailureQ[endPoint], Return[endPoint]];

  startZ = numericRealValue[f /. {xSymbol -> startPoint[[1]], ySymbol -> startPoint[[2]]}];
  If[startZ === $Failed,
    Return[
      makeFailure[
        "InvalidSurfaceStart",
        "The surface does not evaluate to a finite real height at Point A " <> formatPoint[startPoint] <> "."
      ]
    ]
  ];

  endZ = numericRealValue[f /. {xSymbol -> endPoint[[1]], ySymbol -> endPoint[[2]]}];
  If[endZ === $Failed,
    Return[
      makeFailure[
        "InvalidSurfaceEnd",
        "The surface does not evaluate to a finite real height at Point B " <> formatPoint[endPoint] <> "."
      ]
    ]
  ];

  interiorCount = Max[0, Round @ OptionValue[InteriorControlPoints]];
  optimizationSamples = Max[8, Round @ OptionValue[OptimizationSamples]];
  pathSamples = Max[30, Round @ OptionValue[PathSamples]];
  maxIterations = Max[20, Round @ OptionValue[MaxIterations]];
  samePointQ = Norm[endPoint - startPoint] <= 10^-12;

  start3D = Append[startPoint, startZ];
  end3D = Append[endPoint, endZ];

  If[samePointQ,
    routePoints3D = {start3D};
    Return[
      <|
        "XBounds" -> xBounds,
        "YBounds" -> yBounds,
        "StartPoint3D" -> start3D,
        "EndPoint3D" -> end3D,
        "RoutePoints3D" -> routePoints3D,
        "RouteLength" -> 0.,
        "InteriorControlPoints" -> interiorCount,
        "PathSamples" -> pathSamples
      |>
    ]
  ];

  fx = Quiet @ Check[D[f, xSymbol], $Failed];
  fy = Quiet @ Check[D[f, ySymbol], $Failed];
  If[fx === $Failed || fy === $Failed,
    Return[makeFailure["InvalidDerivative", "The surface must be differentiable with respect to both x and y."]]
  ];

  If[interiorCount == 0,
    directCurve = Function[{tau}, (1 - tau) startPoint + tau endPoint];
    renderTs = N @ Subdivide[0, 1, pathSamples - 1];
    routePoints2D = directCurve /@ renderTs;
    routePoints3D = ({#[[1]], #[[2]], numericRealValue[f /. {xSymbol -> #[[1]], ySymbol -> #[[2]]}]} &) /@ routePoints2D;
    If[MemberQ[routePoints3D, {_, _, $Failed}],
      Return[makeFailure["InvalidDirectPath", "The direct surface route encountered a nonnumeric height."]]
    ];
    length = pathLengthFromPoints[routePoints3D];
    Return[
      <|
        "XBounds" -> xBounds,
        "YBounds" -> yBounds,
        "StartPoint3D" -> start3D,
        "EndPoint3D" -> end3D,
        "RoutePoints3D" -> routePoints3D,
        "RouteLength" -> length,
        "InteriorControlPoints" -> interiorCount,
        "PathSamples" -> pathSamples
      |>
    ]
  ];

  controlVars = Flatten@Table[{cx[i], cy[i]}, {i, 1, interiorCount}];
  controlPoints = Join[{startPoint}, Table[{cx[i], cy[i]}, {i, 1, interiorCount}], {endPoint}];
  curve = bernsteinCurveExpression[controlPoints, t];
  velocity = D[curve, t];
  integrand = Sqrt[
    velocity[[1]]^2 +
    velocity[[2]]^2 +
    (
      (fx /. {xSymbol -> curve[[1]], ySymbol -> curve[[2]]}) velocity[[1]] +
      (fy /. {xSymbol -> curve[[1]], ySymbol -> curve[[2]]}) velocity[[2]]
    )^2
  ];
  objective = buildTrapezoidObjective[integrand, optimizationSamples, t];
  constraints = Flatten@Table[
    {
      xBounds[[1]] <= cx[i] <= xBounds[[2]],
      yBounds[[1]] <= cy[i] <= yBounds[[2]]
    },
    {i, 1, interiorCount}
  ];

  optimizationResult = Quiet @ Check[
    NMinimize[
      {objective, And @@ constraints},
      controlVars,
      MaxIterations -> maxIterations,
      Method -> {"NelderMead", "RandomSeed" -> 1337}
    ],
    $Failed
  ];

  If[
    optimizationResult === $Failed ||
    !MatchQ[optimizationResult, {_?NumericQ, {(_Rule) ...}}],
    Return[makeFailure["OptimizationFailure", "The geodesic optimizer did not return a stable route for the current inputs."]]
  ];

  rules = optimizationResult[[2]];
  renderTs = N @ Subdivide[0, 1, pathSamples - 1];
  routePoints2D = Table[N[curve /. rules /. t -> tau], {tau, renderTs}];
  routePoints3D = ({#[[1]], #[[2]], numericRealValue[f /. {xSymbol -> #[[1]], ySymbol -> #[[2]]}]} &) /@ routePoints2D;

  If[
    MemberQ[routePoints3D, {_, _, $Failed}],
    Return[makeFailure["InvalidOptimizedPath", "The optimized route encountered a nonnumeric height on the surface."]]
  ];

  length = pathLengthFromPoints[routePoints3D];

  <|
    "XBounds" -> xBounds,
    "YBounds" -> yBounds,
    "StartPoint3D" -> start3D,
    "EndPoint3D" -> end3D,
    "RoutePoints3D" -> routePoints3D,
    "RouteLength" -> length,
    "InteriorControlPoints" -> interiorCount,
    "PathSamples" -> pathSamples
  |>
];

SurfaceGeodesicPlotter[
  f_,
  {xSymbol_Symbol, xMin_, xMax_},
  {ySymbol_Symbol, yMin_, yMax_},
  startPoint_,
  endPoint_,
  opts : OptionsPattern[]
] := Module[{result},
  result = computeSurfaceGeodesicResult[
    f,
    {xSymbol, xMin, xMax},
    {ySymbol, yMin, yMax},
    startPoint,
    endPoint,
    opts
  ];

  If[FailureQ[result],
    Message[SurfaceGeodesicPlotter::fail, result["MessageText"]];
    Return[$Failed];
  ];

  renderGeodesicResult[result, f, xSymbol, ySymbol, opts]
];

parseAppExpression[exprInput_String, xSymbol_Symbol : x, ySymbol_Symbol : y] := Module[
  {held = Quiet @ Check[ToExpression[exprInput, InputForm, HoldComplete], $Failed], expr, freeSymbols},
  If[held === $Failed,
    makeFailure["ParseFailure", "The surface expression could not be parsed. Use Mathematica syntax in x and y."],
    expr = normalizeExpressionSymbols[ReleaseHold[held], xSymbol, ySymbol];
    freeSymbols = DeleteDuplicates @ Cases[expr, s_Symbol /; Context[Unevaluated[s]] =!= "System`", Infinity];
    If[
      SubsetQ[freeSymbols, {xSymbol, ySymbol}],
      expr,
      makeFailure["InvalidVariables", "Use only the variables x and y in the surface expression."]
    ]
  ]
];

buildAppResult[
  exprInput_String,
  xMin_,
  xMax_,
  yMin_,
  yMax_,
  x1_,
  y1_,
  x2_,
  y2_,
  interiorCount_,
  optimizationSamples_,
  pathSamples_,
  maxIterations_
] := Module[{expr, result},
  expr = parseAppExpression[exprInput, x, y];
  If[FailureQ[expr],
    Return[statusMessagePanel[expr["MessageText"], "error"]]
  ];

  result = computeSurfaceGeodesicResult[
    expr,
    {x, xMin, xMax},
    {y, yMin, yMax},
    {x1, y1},
    {x2, y2},
    InteriorControlPoints -> interiorCount,
    OptimizationSamples -> optimizationSamples,
    PathSamples -> pathSamples,
    MaxIterations -> maxIterations
  ];

  If[FailureQ[result],
    statusMessagePanel[result["MessageText"], "error"],
    renderGeodesicResult[
      result,
      expr,
      x,
      y,
      InteriorControlPoints -> interiorCount,
      OptimizationSamples -> optimizationSamples,
      PathSamples -> pathSamples,
      MaxIterations -> maxIterations
    ]
  ]
];

SurfaceGeodesicPlotterApp[] := DynamicModule[
  {
    exprInput = "Sin[x] Cos[y]",
    xMin = -3.,
    xMax = 3.,
    yMin = -3.,
    yMax = 3.,
    x1 = -2.,
    y1 = -1.5,
    x2 = 2.,
    y2 = 1.5,
    interiorCount = 3,
    optimizationSamples = 40,
    pathSamples = 180,
    maxIterations = 250,
    labelColor = RGBColor[0.12, 0.14, 0.18],
    titleColor = RGBColor[0.08, 0.10, 0.14],
    accentColor = RGBColor[0.19, 0.43, 0.78],
    panelBackground = RGBColor[0.965, 0.972, 0.985],
    inputBackground = White,
    appOutput = statusMessagePanel["Click Compute Route to render the surface geodesic.", "neutral"]
  },
  Panel[
    Grid[
      {{
        Pane[
          Column[
            {
              Style["Surface Geodesic Plotter", 18, Bold, titleColor],
              Style[
                "Enter an explicit surface z = f(x, y), choose a domain, then solve for the shortest route constrained to that surface.",
                11,
                labelColor
              ],
              uiSectionCard[
                "Surface",
                Grid[
                  {{
                    Style["f(x, y)", 12, Bold, labelColor],
                    InputField[
                      Dynamic[exprInput],
                      String,
                      FieldSize -> {28, 1},
                      Background -> inputBackground,
                      BaseStyle -> {FontColor -> labelColor}
                    ]
                  }},
                  Alignment -> Left,
                  Spacings -> {1.0, 0.6}
                ]
              ],
              uiSectionCard[
                "Domain",
                Grid[
                  {
                    {
                      Style["x range", 12, Bold, labelColor],
                      Row[{
                        InputField[
                          Dynamic[xMin],
                          Number,
                          FieldSize -> 7,
                          Background -> inputBackground,
                          BaseStyle -> {FontColor -> labelColor}
                        ],
                        Style[" to ", 12, labelColor],
                        InputField[
                          Dynamic[xMax],
                          Number,
                          FieldSize -> 7,
                          Background -> inputBackground,
                          BaseStyle -> {FontColor -> labelColor}
                        ]
                      }]
                    },
                    {
                      Style["y range", 12, Bold, labelColor],
                      Row[{
                        InputField[
                          Dynamic[yMin],
                          Number,
                          FieldSize -> 7,
                          Background -> inputBackground,
                          BaseStyle -> {FontColor -> labelColor}
                        ],
                        Style[" to ", 12, labelColor],
                        InputField[
                          Dynamic[yMax],
                          Number,
                          FieldSize -> 7,
                          Background -> inputBackground,
                          BaseStyle -> {FontColor -> labelColor}
                        ]
                      }]
                    }
                  },
                  Alignment -> Left,
                  Spacings -> {1.0, 0.8}
                ]
              ],
              uiSectionCard[
                "Endpoints",
                Grid[
                  {
                    {
                      Style["Point A (x, y)", 12, Bold, labelColor],
                      Row[{
                        InputField[
                          Dynamic[x1],
                          Number,
                          FieldSize -> 7,
                          Background -> inputBackground,
                          BaseStyle -> {FontColor -> labelColor}
                        ],
                        Style[", ", 12, labelColor],
                        InputField[
                          Dynamic[y1],
                          Number,
                          FieldSize -> 7,
                          Background -> inputBackground,
                          BaseStyle -> {FontColor -> labelColor}
                        ]
                      }]
                    },
                    {
                      Style["Point B (x, y)", 12, Bold, labelColor],
                      Row[{
                        InputField[
                          Dynamic[x2],
                          Number,
                          FieldSize -> 7,
                          Background -> inputBackground,
                          BaseStyle -> {FontColor -> labelColor}
                        ],
                        Style[", ", 12, labelColor],
                        InputField[
                          Dynamic[y2],
                          Number,
                          FieldSize -> 7,
                          Background -> inputBackground,
                          BaseStyle -> {FontColor -> labelColor}
                        ]
                      }]
                    }
                  },
                  Alignment -> Left,
                  Spacings -> {1.0, 0.8}
                ]
              ],
              uiSectionCard[
                "Solver Quality",
                Grid[
                  {
                    {
                      Style["Interior controls", 12, Bold, labelColor],
                      SetterBar[
                        Dynamic[interiorCount],
                        {0, 2, 3, 4},
                        BaseStyle -> {FontColor -> White, FontSize -> 11, FontWeight -> Bold},
                        Background -> accentColor
                      ]
                    },
                    {
                      Style["Optimization samples", 12, Bold, labelColor],
                      SetterBar[
                        Dynamic[optimizationSamples],
                        {24, 40, 56, 72},
                        BaseStyle -> {FontColor -> White, FontSize -> 11, FontWeight -> Bold},
                        Background -> accentColor
                      ]
                    },
                    {
                      Style["Path samples", 12, Bold, labelColor],
                      SetterBar[
                        Dynamic[pathSamples],
                        {120, 180, 240, 320},
                        BaseStyle -> {FontColor -> White, FontSize -> 11, FontWeight -> Bold},
                        Background -> accentColor
                      ]
                    },
                    {
                      Style["Max iterations", 12, Bold, labelColor],
                      SetterBar[
                        Dynamic[maxIterations],
                        {120, 250, 400, 600},
                        BaseStyle -> {FontColor -> White, FontSize -> 11, FontWeight -> Bold},
                        Background -> accentColor
                      ]
                    }
                  },
                  Alignment -> Left,
                  Spacings -> {1.0, 0.9}
                ]
              ],
              Row[
                {
                  Button[
                    "Compute Route",
                    appOutput = buildAppResult[
                      exprInput,
                      xMin,
                      xMax,
                      yMin,
                      yMax,
                      x1,
                      y1,
                      x2,
                      y2,
                      interiorCount,
                      optimizationSamples,
                      pathSamples,
                      maxIterations
                    ],
                    Method -> "Queued",
                    ImageSize -> 170,
                    BaseStyle -> {FontColor -> White, FontWeight -> Bold}
                  ],
                  Spacer[10],
                  Button[
                    "Load Example",
                    (
                      exprInput = "Sin[x] Cos[y]";
                      xMin = -3.; xMax = 3.;
                      yMin = -3.; yMax = 3.;
                      x1 = -2.; y1 = -1.5;
                      x2 = 2.; y2 = 1.5;
                      interiorCount = 3;
                      optimizationSamples = 40;
                      pathSamples = 180;
                      maxIterations = 250;
                      appOutput = statusMessagePanel["Example loaded. Click Compute Route to solve it.", "success"];
                    ),
                    ImageSize -> 150,
                    BaseStyle -> {FontColor -> White, FontWeight -> Bold}
                  ]
                }
              ]
            },
            Spacings -> 1.0
          ],
          {390, 760},
          Scrollbars -> {False, True}
        ],
        Pane[
          Dynamic[appOutput, TrackedSymbols :> {appOutput}],
          {760, 760},
          Scrollbars -> Automatic
        ]
      }},
      Alignment -> {Left, Top},
      Spacings -> {1.4, 0}
    ],
    Background -> panelBackground,
    BaseStyle -> {FontColor -> labelColor}
  ]
];

End[]
EndPackage[]
