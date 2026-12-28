import InputField from '../common/InputField';
import { useLanguage } from '../../context/LanguageContext';

const FIELD_META = {
  chest: { key: 'chest', fallback: 'Chest', placeholder: 'e.g. 38' },
  waist: { key: 'waist', fallback: 'Waist', placeholder: 'e.g. 32' },
  hips: { key: 'hips', fallback: 'Hips', placeholder: 'e.g. 40' },
  shoulder: { key: 'shoulderWidth', fallback: 'Shoulder Width', placeholder: 'e.g. 17' },
  sleeves: { key: 'sleeveLength', fallback: 'Sleeve Length', placeholder: 'e.g. 24' },
  neck: { key: 'neck', fallback: 'Neck', placeholder: 'e.g. 16' },
  length: { key: 'totalLength', fallback: 'Total Length', placeholder: 'e.g. 29' },
  frontNeck: { key: 'frontNeck', fallback: 'Front Neck', placeholder: 'e.g. 7.5' },
  backNeck: { key: 'backNeck', fallback: 'Back Neck', placeholder: 'e.g. 9' },
  inseam: { key: 'inseam', fallback: 'Inseam', placeholder: 'e.g. 32' },
  thigh: { key: 'thigh', fallback: 'Thigh', placeholder: 'e.g. 22' },
  rise: { key: 'rise', fallback: 'Rise', placeholder: 'e.g. 11' },
  bottom: { key: 'bottom', fallback: 'Bottom', placeholder: 'e.g. 14' },
  lehengaLength: { key: 'lehengaLength', fallback: 'Lehenga Length', placeholder: 'e.g. 40' },
  choliLength: { key: 'choliLength', fallback: 'Choli Length', placeholder: 'e.g. 14' },
};

export const MeasurementForm = ({ apparelType, fields = null, measurements, onChange }) => {
  const { t } = useLanguage();

  const handleNumChange = (e) => {
    const { name, value } = e.target;
    if (value === '') {
      onChange({
        ...measurements,
        [name]: ''
      });
      return;
    }
    const num = parseFloat(value);
    if (isNaN(num) || num < 0 || num > 200) {
      return;
    }
    onChange({
      ...measurements,
      [name]: num
    });
  };

  const handleTextChange = (e) => {
    const { name, value } = e.target;
    onChange({
      ...measurements,
      [name]: value
    });
  };

  const isBlouseOrLehenga = apparelType === 'Blouse' || apparelType === 'Lehenga';
  const isPantOrSuit = apparelType === 'Pants' || apparelType === 'Suit';

  // Helper with fallbacks for translations
  const tf = (key, fallback) => {
    const val = t(key);
    return val === key ? fallback : val;
  };

  const apparelTypeLabel = apparelType
    ? tf('apparel' + apparelType, apparelType)
    : apparelType;

  // Dynamic length label
  const getLengthLabel = () => {
    if (apparelType === 'Blouse') return tf('blouseLength', 'Blouse Length');
    if (apparelType === 'Pants') return tf('pantsLength', 'Pants Length');
    return tf('totalLength', 'Total Length');
  };

  const configuredFields = Array.isArray(fields)
    ? fields.map((f) => String(f || '').trim()).filter(Boolean)
    : [];

  const getFieldLabel = (fieldName) => {
    if (fieldName === 'length') return getLengthLabel();
    if (fieldName === 'chest' && isBlouseOrLehenga) return tf('bust', 'Bust');
    const meta = FIELD_META[fieldName];
    if (meta) return tf(meta.key, meta.fallback);
    return tf(fieldName, fieldName);
  };

  return (
    <div className="flex flex-col gap-6 w-full">
      <div className="flex items-center justify-between">
        <h4 className="text-sm font-bold text-color-accent-purple uppercase tracking-wider">
          {tf('anatomicalMeasurements', 'Anatomical Measurements')}
        </h4>
        <span className="text-[10px] font-bold text-text-muted px-2 py-0.5 bg-bg-primary rounded border border-border-subtle uppercase">
          {tf('apparelTypeLabel', 'Apparel Type')}: {apparelTypeLabel}
        </span>
      </div>

      {configuredFields.length > 0 ? (
        <div className="grid grid-cols-2 md:grid-cols-3 gap-4">
          {configuredFields.map((fieldName) => (
            <InputField
              key={fieldName}
              label={getFieldLabel(fieldName)}
              name={fieldName}
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements[fieldName] ?? ''}
              onChange={handleNumChange}
              placeholder={FIELD_META[fieldName]?.placeholder || 'e.g. 0'}
            />
          ))}
        </div>
      ) : (
      <div className="grid grid-cols-2 md:grid-cols-3 gap-4">
        {/* Common Parameters */}
        {apparelType !== 'Pants' && (
          <>
            <InputField
              label={isBlouseOrLehenga ? tf('bust', 'Bust') : tf('chest', 'Chest')}
              name="chest"
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements.chest || ''}
              onChange={handleNumChange}
              placeholder="e.g. 38"
            />
            <InputField
              label={tf('waist', 'Waist')}
              name="waist"
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements.waist || ''}
              onChange={handleNumChange}
              placeholder="e.g. 32"
            />
            <InputField
              label={tf('hips', 'Hips')}
              name="hips"
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements.hips || ''}
              onChange={handleNumChange}
              placeholder="e.g. 40"
            />
            <InputField
              label={tf('shoulderWidth', 'Shoulder Width')}
              name="shoulder"
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements.shoulder || ''}
              onChange={handleNumChange}
              placeholder="e.g. 17"
            />
            <InputField
              label={tf('sleeveLength', 'Sleeve Length')}
              name="sleeves"
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements.sleeves || ''}
              onChange={handleNumChange}
              placeholder="e.g. 24"
            />
          </>
        )}

        {/* Shirt/Suit/Kurta Parameters */}
        {apparelType !== 'Pants' && !isBlouseOrLehenga && (
          <InputField
            label={tf('neck', 'Neck')}
            name="neck"
            type="number"
            min="0"
            max="200"
            step="0.1"
            value={measurements.neck || ''}
            onChange={handleNumChange}
            placeholder="e.g. 16"
          />
        )}

        {/* Blouse Specific Parameters */}
        {apparelType === 'Blouse' && (
          <>
            <InputField
              label={tf('frontNeck', 'Front Neck')}
              name="frontNeck"
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements.frontNeck || ''}
              onChange={handleNumChange}
              placeholder="e.g. 7.5"
            />
            <InputField
              label={tf('backNeck', 'Back Neck')}
              name="backNeck"
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements.backNeck || ''}
              onChange={handleNumChange}
              placeholder="e.g. 9"
            />
          </>
        )}

        {/* Lehenga Specific Parameters */}
        {apparelType === 'Lehenga' && (
          <>
            <InputField
              label={tf('lehengaLength', 'Lehenga Length')}
              name="lehengaLength"
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements.lehengaLength || ''}
              onChange={handleNumChange}
              placeholder="e.g. 40"
            />
            <InputField
              label={tf('choliLength', 'Choli Length')}
              name="choliLength"
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements.choliLength || ''}
              onChange={handleNumChange}
              placeholder="e.g. 14"
            />
          </>
        )}

        {/* Pants Specific Parameters */}
        {isPantOrSuit && (
          <>
            {apparelType === 'Pants' && (
              <>
                <InputField
                  label={tf('waist', 'Waist')}
                  name="waist"
                  type="number"
                  min="0"
                  max="200"
                  step="0.1"
                  value={measurements.waist || ''}
                  onChange={handleNumChange}
                  placeholder="e.g. 34"
                />
                <InputField
                  label={tf('hips', 'Hips')}
                  name="hips"
                  type="number"
                  min="0"
                  max="200"
                  step="0.1"
                  value={measurements.hips || ''}
                  onChange={handleNumChange}
                  placeholder="e.g. 40"
                />
              </>
            )}
            <InputField
              label={tf('inseam', 'Inseam')}
              name="inseam"
              type="number"
              min="0"
              max="200"
              step="0.1"
              value={measurements.inseam || ''}
              onChange={handleNumChange}
              placeholder="e.g. 32"
            />
          </>
        )}

        {/* Length parameter */}
        <InputField
          label={getLengthLabel()}
          name="length"
          type="number"
          min="0"
          max="200"
          step="0.1"
          value={measurements.length || ''}
          onChange={handleNumChange}
          placeholder="e.g. 29"
        />
      </div>
      )}

      {/* Special Sewing Notes */}
      <div className="flex flex-col gap-2">
        <label className="text-sm font-medium text-text-muted">{tf('specialSewingStyleNotes', 'Special Sewing / Style Notes')}</label>
        <textarea
          name="notes"
          value={measurements.notes || ''}
          onChange={handleTextChange}
          placeholder={tf('specialNotesPlaceholder', 'Write any specific client requests or details here...')}
          className="w-full h-24 px-4 py-3 bg-bg-input border border-border-medium rounded-xl text-text-main placeholder:text-text-muted/50 outline-none focus:border-color-accent-purple transition-all duration-200 resize-none text-sm"
        />
      </div>
    </div>
  );
};

export default MeasurementForm;
