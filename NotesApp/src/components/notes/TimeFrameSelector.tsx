import React from 'react';
import { View, Text, TouchableOpacity, StyleSheet } from 'react-native';
import { TimeFrame } from '../../types/models';

interface TimeFrameSelectorProps {
  selectedTimeFrame: TimeFrame;
  onSelectTimeFrame: (timeFrame: TimeFrame) => void;
}

const TIME_FRAMES: TimeFrame[] = ['One week', 'One month', 'One year'];

const TimeFrameSelector: React.FC<TimeFrameSelectorProps> = ({ 
  selectedTimeFrame, 
  onSelectTimeFrame 
}) => {
  return (
    <View style={styles.container}>
      <Text style={styles.label}>Time Frame</Text>
      <View style={styles.buttonContainer}>
        {TIME_FRAMES.map((timeFrame) => (
          <TouchableOpacity
            key={timeFrame}
            style={[
              styles.button,
              selectedTimeFrame === timeFrame && styles.buttonSelected,
            ]}
            onPress={() => onSelectTimeFrame(timeFrame)}
          >
            <Text
              style={[
                styles.buttonText,
                selectedTimeFrame === timeFrame && styles.buttonTextSelected,
              ]}
            >
              {timeFrame}
            </Text>
          </TouchableOpacity>
        ))}
      </View>
    </View>
  );
};

const styles = StyleSheet.create({
  container: {
    marginBottom: 20,
  },
  label: {
    color: '#FFFFFF',
    fontSize: 16,
    fontWeight: '600',
    marginBottom: 12,
  },
  buttonContainer: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: 10,
  },
  button: {
    flex: 1,
    paddingVertical: 12,
    borderRadius: 8,
    backgroundColor: '#1A1A1A',
    borderWidth: 1,
    borderColor: '#333333',
    alignItems: 'center',
    minWidth: 100,
  },
  buttonSelected: {
    backgroundColor: '#FFFFFF',
    borderColor: '#FFFFFF',
  },
  buttonText: {
    color: '#CCCCCC',
    fontSize: 14,
    fontWeight: '500',
  },
  buttonTextSelected: {
    color: '#000000',
    fontWeight: '600',
  },
});

export default TimeFrameSelector;
