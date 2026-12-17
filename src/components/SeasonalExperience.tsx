import './seasonal.css';

export type SeasonalTheme = 'christmas' | 'new-year' | null;

function ChristmasTree() {
  return (
    <div className="seasonal-tree" aria-hidden="true">
      <svg viewBox="0 0 180 240" role="presentation">
        <defs>
          <linearGradient id="treeGreen" x1="0" x2="1" y1="0" y2="1">
            <stop offset="0%" stopColor="#347c50"/>
            <stop offset="100%" stopColor="#083c29"/>
          </linearGradient>
          <radialGradient id="treeGold">
            <stop offset="0%" stopColor="#fff6c8"/>
            <stop offset="100%" stopColor="#d7a83e"/>
          </radialGradient>
        </defs>
        <path d="M90 8 L98 25 L116 28 L103 41 L106 59 L90 50 L74 59 L77 41 L64 28 L82 25Z"
          fill="url(#treeGold)" className="tree-star"/>
        <path d="M90 37 L43 105 L137 105Z" fill="url(#treeGreen)"/>
        <path d="M90 70 L25 151 L155 151Z" fill="url(#treeGreen)"/>
        <path d="M90 112 L10 198 L170 198Z" fill="url(#treeGreen)"/>
        <path d="M79 191 H101 V229 H79Z" fill="#79502e"/>
        <path d="M53 92 Q90 117 128 91 M34 139 Q90 172 146 139 M19 181 Q90 211 161 181"
          fill="none" stroke="#d9b55e" strokeWidth="2.8"/>
        <g fill="#d9ae54" stroke="#f8e5a6" strokeWidth="1.5">
          <circle cx="72" cy="84" r="5"/>
          <circle cx="112" cy="101" r="5"/>
          <circle cx="49" cy="139" r="6"/>
          <circle cx="130" cy="147" r="6"/>
          <circle cx="87" cy="126" r="5"/>
          <circle cx="68" cy="176" r="6"/>
          <circle cx="113" cy="184" r="6"/>
          <circle cx="91" cy="157" r="5"/>
        </g>
        <g fill="#a92c35" stroke="#f0c7a0" strokeWidth="1">
          <circle cx="91" cy="72" r="4"/>
          <circle cx="91" cy="111" r="5"/>
          <circle cx="39" cy="164" r="5"/>
          <circle cx="142" cy="169" r="5"/>
        </g>
        <g>
          <rect x="24" y="202" width="38" height="27" rx="2" fill="#9c2732"/>
          <path d="M43 202 V229 M24 213 H62" stroke="#e7c56f" strokeWidth="4"/>
          <rect x="113" y="205" width="40" height="24" rx="2" fill="#c39b48"/>
          <path d="M133 205 V229 M113 215 H153" stroke="#fff0c0" strokeWidth="3"/>
        </g>
      </svg>
    </div>
  );
}

function Fireworks() {
  return (
    <div className="seasonal-fireworks" aria-hidden="true">
      <i className="firework firework-one"/>
      <i className="firework firework-two"/>
      <i className="firework firework-three"/>
      <i className="firework firework-four"/>
      <div className="new-year-year">2027</div>
    </div>
  );
}

function FlowerSplash() {
  return (
    <div className="flower-splash" aria-hidden="true">
      {[0, 1, 2].map(n => (
        <div className={`flower-bloom flower-bloom-${n}`} key={n}>
          {Array.from({length: 8}, (_, i) =>
            <i className="flower-petal" key={i}/>
          )}
          <i className="flower-centre"/>
        </div>
      ))}
    </div>
  );
}

export function SeasonalExperience({
  theme,
  showFlowers
}: {
  theme: SeasonalTheme;
  showFlowers: boolean;
}) {
  return (
    <>
      {theme && (
        <>
          <div className={`seasonal-banner seasonal-banner-${theme}`}>
            <div className="seasonal-banner-copy">
              <span className="seasonal-overline">
                {theme === 'christmas'
                  ? 'SEASON’S GREETINGS FROM FIXIT 9JA'
                  : 'A NEW CHAPTER BEGINS'}
              </span>
              <strong>
                {theme === 'christmas'
                  ? 'MERRY CHRISTMAS'
                  : 'HAPPY NEW YEAR'}
              </strong>
              {theme === 'new-year' && <b className="seasonal-banner-year">2027</b>}
              <span className="seasonal-subline">
                {theme === 'christmas'
                  ? 'Together, let us build stronger communities.'
                  : 'Together, let us make 2027 a year of community action.'}
              </span>
            </div>
          </div>

          {theme === 'christmas' ? (
            <div className="seasonal-atmosphere" aria-hidden="true">
              <div className="seasonal-snow">
                {Array.from({length: 42}, (_, i) => (
                  <i key={i} style={{
                    left: `${(i * 37) % 100}%`,
                    animationDelay: `-${(i * 1.73) % 15}s`,
                    animationDuration: `${9 + (i % 8)}s`,
                    opacity: 0.3 + (i % 5) * 0.12
                  }}/>
                ))}
              </div>
              <ChristmasTree/>
            </div>
          ) : <Fireworks/>}
        </>
      )}

      {showFlowers && <FlowerSplash/>}
    </>
  );
}
