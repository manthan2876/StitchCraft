import { useMemo } from 'react';
import { useLanguage } from '../context/LanguageContext';
import { createLocalizedValidators } from '../utils/localizedValidation';

export const useLocalizedValidators = () => {
  const { t, language } = useLanguage();
  return useMemo(() => createLocalizedValidators(t), [t, language]);
};

export default useLocalizedValidators;
