#!/usr/bin/env python3
"""Compile the actual patched kernel conversion functions against known vectors.

Usage: python3 tests/check_battery_scaling.py /path/to/patched/linux
Does not require or access a tablet.
"""
from pathlib import Path
import re
import subprocess
import sys
import tempfile

kernel = Path(sys.argv[1])
source = (kernel / 'drivers/iio/adc/qcom-vadc-common.c').read_text()
def function(text, name):
    pattern = r'(?:static (?:inline )?)?(?:int|s64) ' + name + r'\([^;]*?\)\n\{.*?\n\}'
    matches = re.findall(pattern, text, re.S)
    assert len(matches) == 1, name
    return matches[0]

table = re.search(r'static const struct vadc_map_pt adcmap_mrr_batt_therm_30k\[\] = \{.*?\n\};', source, re.S).group()
code = '''
#include <assert.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
typedef int64_t s64;
typedef int32_t s32;
typedef uint32_t u32;
typedef uint16_t u16;
#define ARRAY_SIZE(x) (sizeof(x) / sizeof((x)[0]))
#define VADC5_MAX_CODE 0x7fff
struct vadc_map_pt { s32 x, y; };
struct u32_fract { u32 numerator, denominator; };
struct adc5_data { u32 full_scale_code_volt; };
static s64 div64_s64(s64 x, s64 y) { return x / y; }
'''
code += table + '\n'
code += function((kernel / 'include/linux/fixp-arith.h').read_text(), 'fixp_linear_interpolate') + '\n'
for name in ('qcom_vadc_map_voltage_temp', 'qcom_vadc_scale_code_voltage_factor', 'qcom_vadc_scale_mrr_batt_therm'):
    code += function(source, name) + '\n'
code += '''
static int convert_mv(unsigned int mv, int *result)
{
    const struct u32_fract ratio = {1, 1};
    const struct adc5_data data = {0x70e4};
    unsigned int raw = (mv * data.full_scale_code_volt + 1874) / 1875;
    return qcom_vadc_scale_mrr_batt_therm(&ratio, &data, raw, result);
}
int main(void)
{
    /* Original vendor LUT anchor points, negative temperatures and a midpoint.
     * Expected values are milli-C, not deci-C. */
    const int vectors[][2] = {{1626,-40000},{892,0},{538,20000},{469,25000},
                              {407,30000},{305,40000},{228,50000},{62,98000}};
    int result;
    for (unsigned int i = 0; i < ARRAY_SIZE(vectors); i++) {
        assert(!convert_mv(vectors[i][0], &result));
        assert(result == vectors[i][1]);
    }
    assert(convert_mv(0, &result) == -ERANGE);
    assert(convert_mv(1875, &result) == -ERANGE);
    const struct u32_fract ratio = {1, 1};
    const struct adc5_data data = {0x70e4};
    assert(qcom_vadc_scale_mrr_batt_therm(&ratio, &data, 0xffff, &result) == -ERANGE);
    /* Decreasing thermistor voltage must not decrease temperature. */
    int previous = -40001;
    for (unsigned int mv = 1626; mv >= 62; mv--) {
        assert(!convert_mv(mv, &result));
        assert(result >= previous);
        previous = result;
    }
    puts("Battery conversion: known vectors, units, monotonicity and faults passed");
    return 0;
}
'''
with tempfile.TemporaryDirectory(prefix='mrr-batt-test-') as tmp:
    src, binary = Path(tmp) / 'test.c', Path(tmp) / 'test'
    src.write_text(code)
    subprocess.run(['gcc', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined', str(src), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
