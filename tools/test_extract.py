"""Guard the extraction policy with tiny examples, no raw cache needed."""
import unittest

from extract import manifest, tools


class Policy(unittest.TestCase):
    def test_scopes_and_numeric_bullets(self):
        md = """### Tools
- A 1.2
- A 1.3.4
- Ruby 3.0.2p107
- B 1.2.3.4
- GNU C++ 14.0.0, 14.2.1, 15.0
- Clang-tidy 19.1.0
1. Numbered 1.2.3
## Another section
- Escaped 1.2
### Cached Tools
#### Python
- 3.11.9
- 3.11.10
# Footer
- 3.11.11"""
        self.assertEqual(tools(md), {
            'A 1.2', 'A 1.3.4', 'GNU C++ 14.x', 'GNU C++ 15.x', 'Clang-tidy 19.1.0',
            'cache Python 3.11.9', 'cache Python 3.11.10'
        })

    def test_encoding_is_reversible(self):
        m = manifest('test', {'a': {'a+b', 'a b', 'a%20b'}}, {})
        self.assertEqual(m['before'][0]['items'], ['a%20b', 'a%2520b', 'a+b'])

    def test_length_measured_after_escaping(self):
        manifest('test', {'ok': {'a' * 125 + ' '}}, {})
        with self.assertRaises(ValueError):
            manifest('test', {'long': {'a' * 126 + ' '}}, {})


if __name__ == '__main__':
    unittest.main()
